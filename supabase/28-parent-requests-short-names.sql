-- Parents request open times (one per child per week, admin approves). Tutors and parents see "First L."
create function public.short_name(p text) returns text language sql immutable as $$
  select regexp_replace(btrim(coalesce(p, '')), '\s+(\S)\S*$', ' \1.') $$;

create table public.session_requests (
  id uuid primary key default gen_random_uuid(),
  slot_id uuid not null unique references public.availability_slots(id) on delete cascade,
  child_id uuid not null references public.children(id) on delete cascade,
  subject text not null,
  created_at timestamptz not null default now());
alter table public.session_requests enable row level security;
revoke all on public.session_requests from anon, authenticated;

create or replace function public.tutor_is_full(p_tutor uuid, p_when timestamptz) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select (select count(*) from (
      select starts_at from sessions where tutor_id = p_tutor and status in ('proposed','confirmed','reported','completed')
      union all
      select a.starts_at from session_requests r join availability_slots a on a.id = r.slot_id where a.tutor_id = p_tutor) x
    where date_trunc('month', x.starts_at at time zone 'America/New_York') = date_trunc('month', p_when at time zone 'America/New_York'))
    >= (select max_per_month from tutor_profiles where id = p_tutor)
$$;

create function public.parent_open_times()
returns table (slot_id uuid, starts_at timestamptz, tutor_name text, child_id uuid, child_name text, subject text)
language sql stable security definer set search_path to 'public' as $$
  select s.id, s.starts_at, short_name(p.full_name), c.id, c.nickname, sub
    from availability_slots s
    join tutor_profiles t on t.id = s.tutor_id
    join profiles p on p.id = t.id
    join children c on c.parent_id = auth.uid() and c.subjects && t.subjects
    cross join lateral unnest(c.subjects) sub
   where s.starts_at > now() and sub = any(t.subjects) and (s.subject is null or s.subject = sub)
     and can_meet(c.parent_id, t.id) and not tutor_is_full(t.id, s.starts_at)
     and not exists (select 1 from session_requests r join availability_slots a on a.id = r.slot_id
           where (a.tutor_id = t.id or r.child_id = c.id)
             and tstzrange(a.starts_at, a.starts_at + interval '60 minutes') && tstzrange(s.starts_at, s.starts_at + interval '60 minutes'))
     and not exists (select 1 from sessions x where x.status in ('proposed','confirmed') and (x.tutor_id = t.id or x.child_id = c.id)
             and tstzrange(x.starts_at, x.ends_at) && tstzrange(s.starts_at, s.starts_at + interval '60 minutes'))
     -- one session per child per week (Monday to Sunday)
     and not exists (select 1 from (
             select x.starts_at from sessions x where x.child_id = c.id and x.status in ('proposed','confirmed','reported','completed')
             union all select a.starts_at from session_requests r join availability_slots a on a.id = r.slot_id where r.child_id = c.id) w
           where date_trunc('week', w.starts_at at time zone 'America/New_York') = date_trunc('week', s.starts_at at time zone 'America/New_York'))
   order by (select count(*) from sessions x where x.tutor_id = t.id and x.status in ('confirmed','reported','completed')
              and date_trunc('month', x.starts_at) = date_trunc('month', s.starts_at)), s.starts_at
$$;

create function public.request_time(p_slot uuid, p_child uuid, p_subject text) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  perform pg_advisory_xact_lock(hashtext(p_child::text));
  if not exists (select 1 from parent_open_times() o where o.slot_id = p_slot and o.child_id = p_child and o.subject = p_subject)
  then raise exception 'That time is no longer available'; end if;
  insert into session_requests (slot_id, child_id, subject) values (p_slot, p_child, p_subject);
end $$;

create function public.my_requests()
returns table (id uuid, starts_at timestamptz, subject text, tutor_name text, child_name text)
language sql stable security definer set search_path to 'public' as $$
  select r.id, s.starts_at, r.subject, short_name(p.full_name), c.nickname
    from session_requests r join availability_slots s on s.id = r.slot_id
    join children c on c.id = r.child_id join profiles p on p.id = s.tutor_id
   where c.parent_id = auth.uid() and s.starts_at > now() order by s.starts_at
$$;

create function public.cancel_request(p_id uuid) returns void
language sql security definer set search_path to 'public' as $$
  delete from session_requests r using children c where r.id = p_id and c.id = r.child_id and c.parent_id = auth.uid()
$$;

create function public.admin_requests() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  return jsonb_build_object(
    'requests', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'starts_at', s.starts_at, 'subject', r.subject,
          'tutor', t.full_name, 'child', concat_ws(' ', c.nickname, c.last_name), 'parent', p.full_name) order by s.starts_at)
        from session_requests r join availability_slots s on s.id = r.slot_id join profiles t on t.id = s.tutor_id
        join children c on c.id = r.child_id join profiles p on p.id = c.parent_id where s.starts_at > now()), '[]'::jsonb),
    'counts', coalesce((select jsonb_object_agg(child_id, n) from (select child_id, count(*) n from sessions
        where child_id is not null and status in ('proposed','confirmed','reported','completed') group by child_id) q), '{}'::jsonb));
end $$;

create function public.admin_answer_request(p_id uuid, p_approve boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
declare r session_requests; s availability_slots; c children;
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  delete from session_requests where id = p_id returning * into r;
  if r.id is null then raise exception 'That request is gone'; end if;
  if not p_approve then return; end if;
  select * into s from availability_slots where id = r.slot_id and starts_at > now();
  select * into c from children where id = r.child_id;
  if s.id is null or not can_meet(c.parent_id, s.tutor_id) then raise exception 'That time can no longer be booked'; end if;
  insert into sessions (tutor_id, child_id, parent_id, subject, starts_at, ends_at, status, room)
  values (s.tutor_id, c.id, c.parent_id, r.subject, s.starts_at, s.starts_at + interval '60 minutes', 'confirmed',
          'axion-' || replace(gen_random_uuid()::text, '-', ''));
end $$;

revoke all on function public.parent_open_times(), public.request_time(uuid,uuid,text), public.my_requests(), public.cancel_request(uuid),
  public.admin_requests(), public.admin_answer_request(uuid,boolean) from public, anon;
grant execute on function public.parent_open_times(), public.request_time(uuid,uuid,text), public.my_requests(), public.cancel_request(uuid),
  public.admin_requests(), public.admin_answer_request(uuid,boolean) to authenticated;

do $$ begin
  execute replace(pg_get_functiondef('public.admin_match_options()'::regprocedure),
    'and not tutor_is_full(t.id, s.starts_at)', 'and not tutor_is_full(t.id, s.starts_at) and not exists (select 1 from session_requests q where q.slot_id = s.id)');
  execute replace(replace(pg_get_functiondef('public.my_sessions()'::regprocedure),
    'nullif(concat_ws('' '', c.nickname, c.last_name), '''')',
    'nullif(case when is_admin() then concat_ws('' '', c.nickname, c.last_name) else short_name(concat_ws('' '', c.nickname, c.last_name)) end, '''')'),
    'split_part(trim(p.full_name), '' '', 1)', 'case when is_admin() then p.full_name else short_name(p.full_name) end');
end $$;
