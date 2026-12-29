-- Tutors send their application as part of signing up.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare r text := case when new.raw_user_meta_data->>'role' = 'tutor' then 'tutor' else 'parent' end;
  a jsonb := new.raw_user_meta_data->'application';
  subs text[];
begin
  insert into public.profiles (id, role, full_name)
  values (new.id, r, left(coalesce(new.raw_user_meta_data->>'full_name',''), 100));
  if r = 'tutor' then
    if a is null or jsonb_typeof(a) <> 'object' or jsonb_typeof(a->'answers') is distinct from 'object' then
      raise exception 'application required';
    end if;
    subs := array(select distinct jsonb_array_elements_text(a->'subjects'));
    if exists (select 1 from unnest(subs) s where coalesce(trim(a->'answers'->>s), '') = '') then
      raise exception 'every subject needs an answer';
    end if;
    insert into public.tutor_profiles (id, grade, subjects)
    values (new.id, (new.raw_user_meta_data->>'grade')::int, subs);
    insert into public.tutor_applications
      (tutor_id, high_school, subjects, why, answers, interview_times, languages, other_languages)
    values (new.id, a->>'high_school', subs, a->>'why', a->'answers', a->>'interview_times',
      array(select jsonb_array_elements_text(coalesce(a->'languages', '[]'::jsonb))),
      coalesce(a->>'other_languages', ''));
    -- Keep long answers out of the login token.
    update auth.users set raw_user_meta_data = raw_user_meta_data - 'application' where id = new.id;
  end if;
  return new;
end $$;
