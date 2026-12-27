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
