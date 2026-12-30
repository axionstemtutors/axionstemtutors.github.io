-- Approved tutors can drop subjects, request new ones, and choose a subject per open time.
alter table public.availability_slots add column subject text check (subject in ('Math','Science','Computer science'));
grant insert (subject) on public.availability_slots to authenticated;

create function public.check_slot_subject() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare subs text[];
begin
  select subjects into subs from tutor_profiles where id = new.tutor_id;
  if new.subject is null and cardinality(subs) = 1 then new.subject := subs[1]; end if;
  if new.subject is null or not new.subject = any(subs) then raise exception 'Choose one of your subjects'; end if;
  return new;
end $$;
revoke all on function public.check_slot_subject() from public, anon, authenticated;
create trigger check_slot_subject before insert on public.availability_slots
  for each row execute function public.check_slot_subject();

create table public.tutor_subject_requests (
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  subject text not null check (subject in ('Math','Science','Computer science')),
  answer text not null,
  created_at timestamptz not null default now(),
  primary key (tutor_id, subject));
alter table public.tutor_subject_requests enable row level security;
revoke all on public.tutor_subject_requests from anon, authenticated;
grant select on public.tutor_subject_requests to authenticated;
create policy "request read" on public.tutor_subject_requests for select to authenticated
  using (tutor_id = auth.uid() or public.is_admin());

create function public.request_subject(p_subject text, p_answer text) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not exists (select 1 from tutor_profiles where id = auth.uid() and status = 'approved' and not p_subject = any(subjects))
  then raise exception 'Not allowed'; end if;
  if word_count(coalesce(p_answer, '')) not between 25 and 200 or char_length(p_answer) > 2000
  then raise exception 'Answer in 25 to 200 words'; end if;
  insert into tutor_subject_requests values (auth.uid(), p_subject, btrim(p_answer))
  on conflict (tutor_id, subject) do update set answer = excluded.answer, created_at = now();
end $$;

create function public.remove_subject(p_subject text) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  update tutor_profiles set subjects = array_remove(subjects, p_subject)
   where id = auth.uid() and p_subject = any(subjects) and cardinality(subjects) > 1;
  if not found then raise exception 'You need at least one subject'; end if;
  delete from availability_slots where tutor_id = auth.uid() and subject = p_subject and starts_at > now();
end $$;

create function public.admin_answer_subject_request(p_tutor uuid, p_subject text, p_approve boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  delete from tutor_subject_requests where tutor_id = p_tutor and subject = p_subject;
  if found and p_approve then
    update tutor_profiles set subjects = array_append(subjects, p_subject)
     where id = p_tutor and not p_subject = any(subjects);
  end if;
end $$;
revoke all on function public.request_subject(text,text), public.remove_subject(text), public.admin_answer_subject_request(uuid,text,boolean) from public, anon;
grant execute on function public.request_subject(text,text), public.remove_subject(text), public.admin_answer_subject_request(uuid,text,boolean) to authenticated;

do $$ begin
  execute replace(pg_get_functiondef('public.admin_match_options()'::regprocedure),
    'sub = any(t.subjects)', 'sub = any(t.subjects) and (s.subject is null or s.subject = sub)');
  execute replace(pg_get_functiondef('public.admin_propose_session(uuid,uuid,text)'::regprocedure),
    'or not p_subject = any(c.subjects)', 'or not p_subject = any(c.subjects) or (s.subject is not null and s.subject <> p_subject)');
end $$;
