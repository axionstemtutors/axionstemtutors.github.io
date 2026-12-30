-- High school city and state, and minimum answer lengths (40 words main, 25 per subject).
alter table public.tutor_applications
  add column school_city text check (char_length(btrim(school_city)) between 2 and 60),
  add column school_state text check (school_state ~ '^[A-Z]{2}$');
grant insert (school_city, school_state), update (school_city, school_state) on public.tutor_applications to authenticated;

create function public.check_application() returns trigger
language plpgsql set search_path to 'public' as $$
begin
  if new.school_city is null or new.school_state is null then raise exception 'High school city and state required'; end if;
  if word_count(new.why) < 40 then raise exception 'Main answer needs at least 40 words'; end if;
  if exists (select 1 from unnest(new.subjects) s where word_count(coalesce(new.answers->>s, '')) < 25)
  then raise exception 'Each subject answer needs at least 25 words'; end if;
  return new;
end $$;
create trigger check_application before insert or update on public.tutor_applications
  for each row execute function public.check_application();

do $$ begin
  execute replace(replace(pg_get_functiondef('public.handle_new_user()'::regprocedure),
    '(tutor_id, high_school,', '(tutor_id, school_city, school_state, high_school,'),
    '(new.id, a->>''high_school'',', '(new.id, a->>''school_city'', a->>''school_state'', a->>''high_school'',');
end $$;
