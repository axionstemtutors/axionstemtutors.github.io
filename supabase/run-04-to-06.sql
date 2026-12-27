-- Runs 04, 05 and 06 in one go. Use only if you have NOT run any of them yet.
-- Run once in Supabase > SQL Editor, BEFORE merging the tutor application pages.
begin;
create or replace function public.word_count(t text) returns int
language sql immutable as $$
  select count(*)::int from regexp_split_to_table(coalesce(t,''), '\s+') w where w <> ''
$$;

create table public.tutor_applications (
  tutor_id uuid primary key references public.tutor_profiles(id) on delete cascade,
  high_school text not null check (char_length(trim(high_school)) between 2 and 100),
  subjects text[] not null check (cardinality(subjects) between 1 and 3
    and subjects <@ array['Math','Science','Computer science']),
  why text not null check (public.word_count(why) between 1 and 200 and char_length(why) <= 2000),
  answers jsonb not null check (jsonb_typeof(answers) = 'object'),
  interview_times text not null check (char_length(trim(interview_times)) between 1 and 300),
  updated_at timestamptz not null default now()
);

-- Every chosen subject needs an answer of 200 words or fewer. Also keeps the tutor's subject list in step.
create or replace function public.check_tutor_application() returns trigger
language plpgsql security definer set search_path = public as $$
declare s text; n int; clean jsonb := '{}';
begin
  foreach s in array new.subjects loop
    n := public.word_count(new.answers->>s);
    if n < 1 or n > 200 or char_length(new.answers->>s) > 2000 then
      raise exception 'Answer the % question in 200 words or fewer', s;
    end if;
    clean := clean || jsonb_build_object(s, new.answers->>s);
  end loop;
  new.answers := clean;
  new.updated_at := now();
  update public.tutor_profiles set subjects = new.subjects where id = new.tutor_id;
  return new;
end $$;
revoke execute on function public.check_tutor_application() from public, anon, authenticated;
create trigger check_tutor_application before insert or update on public.tutor_applications
  for each row execute function public.check_tutor_application();

alter table public.tutor_applications enable row level security;
revoke all on public.tutor_applications from anon, authenticated;
grant select on public.tutor_applications to authenticated;
grant insert (tutor_id, high_school, subjects, why, answers, interview_times) on public.tutor_applications to authenticated;
grant update (high_school, subjects, why, answers, interview_times) on public.tutor_applications to authenticated;

create policy "app read" on public.tutor_applications for select to authenticated
  using (tutor_id = auth.uid() or public.is_admin());
create policy "app insert" on public.tutor_applications for insert to authenticated
  with check (tutor_id = auth.uid() and exists
    (select 1 from public.tutor_profiles t where t.id = auth.uid() and t.status = 'pending'));
create policy "app update" on public.tutor_applications for update to authenticated
  using (tutor_id = auth.uid() and exists
    (select 1 from public.tutor_profiles t where t.id = auth.uid() and t.status = 'pending'))
  with check (tutor_id = auth.uid());

-- The consent form now mentions high school and application answers.
create or replace function public.current_tutor_form_version() returns text
language sql immutable as $$ select 'tv3-2026-12'::text $$;

alter table public.tutor_profiles add column if not exists interviewed_at timestamptz;

-- p_call_confirmed keeps its old name so the page does not break. It now means "interview held".
create or replace function public.admin_set_tutor_status(p_tutor uuid, p_status text, p_call_confirmed boolean default false, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Not allowed'; end if;
  if p_status not in ('pending','approved','rejected') then raise exception 'Bad status'; end if;
  if p_status = 'approved' then
    if not coalesce(p_call_confirmed, false) then
      raise exception 'Please confirm that the interview happened first';
    end if;
    if not exists (select 1 from public.tutor_applications where tutor_id = p_tutor) then
      raise exception 'The tutor has not sent an application yet';
    end if;
    if not exists (select 1 from public.tutor_guardian_consents
                    where tutor_id = p_tutor and form_version = public.current_tutor_form_version()) then
      raise exception 'The guardian has not given consent yet';
    end if;
  end if;
  update public.tutor_profiles
     set status = p_status,
         admin_note = left(p_note, 500),
         approved_at = case when p_status = 'approved' then now() else null end,
         approved_by = case when p_status = 'approved' then auth.uid() else null end,
         interviewed_at = case when p_status = 'approved' then now() else null end
   where id = p_tutor;
end $$;
commit;
-- Run once, after 04-tutor-application.sql.
begin;
alter table public.tutor_applications
  add column languages text[] not null default '{}'
    check (languages <@ array['Scratch','Python','Java','JavaScript']),
  add column other_languages text not null default '' check (char_length(other_languages) <= 100);
grant insert (languages, other_languages) on public.tutor_applications to authenticated;
grant update (languages, other_languages) on public.tutor_applications to authenticated;
commit;
-- Run once, after 05-coding-languages.sql.
begin;
create extension if not exists btree_gist;

create table public.availability_slots (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  starts_at timestamptz not null,
  unique (tutor_id, starts_at)
);
alter table public.availability_slots enable row level security;
revoke all on public.availability_slots from anon, authenticated;
grant select, delete on public.availability_slots to authenticated;
grant insert (tutor_id, starts_at) on public.availability_slots to authenticated;
create policy "slot read" on public.availability_slots for select to authenticated
  using (tutor_id = auth.uid() or public.is_admin());
create policy "slot add" on public.availability_slots for insert to authenticated
  with check (tutor_id = auth.uid() and starts_at > now() and starts_at < now() + interval '70 days'
    and exists (select 1 from public.tutor_profiles t where t.id = auth.uid() and t.status = 'approved'));
create policy "slot delete" on public.availability_slots for delete to authenticated
  using (tutor_id = auth.uid());

-- No direct access: everything goes through the functions below.
create table public.sessions (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  child_id uuid references public.children(id) on delete set null,
  parent_id uuid references public.profiles(id) on delete set null,
  subject text not null check (subject in ('Math','Science','Computer science')),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status text not null default 'proposed'
    check (status in ('proposed','confirmed','declined','cancelled','reported','completed')),
  room text,
  minutes int check (minutes between 1 and 120),
  created_at timestamptz not null default now(),
  exclude using gist (tutor_id with =, tstzrange(starts_at, ends_at) with &&)
    where (status in ('proposed','confirmed')),
  exclude using gist (child_id with =, tstzrange(starts_at, ends_at) with &&)
    where (status in ('proposed','confirmed'))
);
alter table public.sessions enable row level security;
revoke all on public.sessions from anon, authenticated;

-- Is this family and tutor still allowed to meet? (consents, parent verified, tutor approved)
create or replace function public.can_meet(p_parent uuid, p_tutor uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from parent_verifications v where v.parent_id = p_parent and v.status = 'verified')
    and (select count(*) from (
          select distinct on (consent_type) consent_type, granted from consents
           where parent_id = p_parent and form_version = current_consent_version()
           order by consent_type, created_at desc) t
         where granted and consent_type in ('data_collection','video_audio','recording','tutor_volunteers','service_providers')) = 5
    and exists (select 1 from tutor_profiles where id = p_tutor and status = 'approved')
$$;
revoke execute on function public.can_meet(uuid, uuid) from public, anon, authenticated;

create or replace function public.admin_match_options()
returns table (slot_id uuid, starts_at timestamptz, tutor_name text, child_id uuid, nickname text, grade int, subject text)
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  return query
    select s.id, s.starts_at, p.full_name, c.id, c.nickname, c.grade, sub
      from availability_slots s
      join tutor_profiles t on t.id = s.tutor_id
      join profiles p on p.id = t.id
      join children c on c.subjects && t.subjects
      cross join lateral unnest(c.subjects) sub
     where s.starts_at > now() and sub = any(t.subjects) and can_meet(c.parent_id, t.id)
       and not exists (select 1 from sessions x where x.status in ('proposed','confirmed')
             and (x.tutor_id = t.id or x.child_id = c.id)
             and tstzrange(x.starts_at, x.ends_at) && tstzrange(s.starts_at, s.starts_at + interval '80 minutes'))
     order by s.starts_at, c.nickname;
end $$;

create or replace function public.admin_propose_session(p_slot uuid, p_child uuid, p_subject text)
returns void language plpgsql security definer set search_path = public as $$
declare s availability_slots; c children;
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  select * into s from availability_slots where id = p_slot and starts_at > now();
  select * into c from children where id = p_child;
  if s.id is null or c.id is null or not can_meet(c.parent_id, s.tutor_id)
     or not p_subject = any(c.subjects)
     or not exists (select 1 from tutor_profiles where id = s.tutor_id and p_subject = any(subjects))
  then raise exception 'That match is no longer possible'; end if;
  insert into sessions (tutor_id, child_id, parent_id, subject, starts_at, ends_at)
  values (s.tutor_id, c.id, c.parent_id, p_subject, s.starts_at, s.starts_at + interval '80 minutes');
end $$;

-- Parents accept or decline; parents, tutors and admins can cancel.
create or replace function public.answer_session(p_id uuid, p_action text)
returns void language plpgsql security definer set search_path = public as $$
declare x sessions;
begin
  select * into x from sessions where id = p_id for update;
  if x.id is null or not coalesce(auth.uid() in (x.parent_id, x.tutor_id) or is_admin(), false) then
    raise exception 'Not allowed';
  end if;
  if p_action in ('accept','decline') then
    if x.parent_id is distinct from auth.uid() or x.status <> 'proposed' then raise exception 'Not allowed'; end if;
    if p_action = 'accept' then
      if x.starts_at < now() or not can_meet(x.parent_id, x.tutor_id) then raise exception 'This session can no longer be accepted'; end if;
      update sessions set status = 'confirmed',
        room = 'axion-' || replace(gen_random_uuid()::text, '-', '') where id = p_id;
    else
      update sessions set status = 'declined' where id = p_id;
    end if;
  elsif p_action = 'cancel' then
    if x.status not in ('proposed','confirmed') then raise exception 'Not allowed'; end if;
    update sessions set status = 'cancelled', room = null where id = p_id;
  else
    raise exception 'Bad action';
  end if;
end $$;

create or replace function public.report_session(p_id uuid, p_minutes int)
returns void language plpgsql security definer set search_path = public as $$
begin
  update sessions set status = 'reported', minutes = p_minutes
   where id = p_id and tutor_id = auth.uid() and status = 'confirmed' and starts_at < now()
     and p_minutes between 1 and 120;
  if not found then raise exception 'You can only report a session that has started'; end if;
end $$;

create or replace function public.admin_approve_hours(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  update sessions set status = 'completed' where id = p_id and status = 'reported';
end $$;

-- Each person sees only their own sessions, with first names only. Emails are returned to admins only.
create or replace function public.my_sessions()
returns table (id uuid, starts_at timestamptz, subject text, status text, minutes int,
  nickname text, grade int, tutor_name text, room text, parent_email text, tutor_email text)
language sql stable security definer set search_path = public as $$
  select x.id, x.starts_at, x.subject, x.status, x.minutes, c.nickname, c.grade,
    split_part(trim(p.full_name), ' ', 1),
    case when x.status = 'confirmed' and can_meet(x.parent_id, x.tutor_id) then x.room end,
    case when is_admin() then pu.email::text end,
    case when is_admin() then tu.email::text end
  from sessions x
  join profiles p on p.id = x.tutor_id
  left join children c on c.id = x.child_id
  left join auth.users pu on pu.id = x.parent_id
  left join auth.users tu on tu.id = x.tutor_id
  where x.parent_id = auth.uid() or x.tutor_id = auth.uid() or is_admin()
  order by x.starts_at desc
$$;

-- Removing a child cancels their upcoming sessions but keeps tutors' past hours.
create or replace function public.cancel_child_sessions() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update sessions set status = 'cancelled', room = null
   where child_id = old.id and status in ('proposed','confirmed');
  return old;
end $$;
revoke execute on function public.cancel_child_sessions() from public, anon, authenticated;
create trigger cancel_child_sessions before delete on public.children
  for each row execute function public.cancel_child_sessions();

revoke execute on function public.admin_match_options(), public.admin_propose_session(uuid,uuid,text),
  public.answer_session(uuid,text), public.report_session(uuid,int), public.admin_approve_hours(uuid),
  public.my_sessions() from public, anon;
grant execute on function public.admin_match_options(), public.admin_propose_session(uuid,uuid,text),
  public.answer_session(uuid,text), public.report_session(uuid,int), public.admin_approve_hours(uuid),
  public.my_sessions() to authenticated;
commit;
