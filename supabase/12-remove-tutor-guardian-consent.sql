-- Tutors no longer need parent or guardian consent. Family (student) consent is unchanged.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare r text := case when new.raw_user_meta_data->>'role' = 'tutor' then 'tutor' else 'parent' end;
begin
  insert into public.profiles (id, role, full_name)
  values (new.id, r, left(coalesce(new.raw_user_meta_data->>'full_name',''), 100));
  if r = 'tutor' then
    insert into public.tutor_profiles (id, grade, subjects)
    values (new.id, (new.raw_user_meta_data->>'grade')::int,
      array(select jsonb_array_elements_text(new.raw_user_meta_data->'subjects')));
  end if;
  return new;
end $$;

do $$
declare d text; n text;
begin
  d := pg_get_functiondef('public.admin_set_tutor_status(uuid,text,boolean,text)'::regprocedure);
  n := regexp_replace(d, 'if not exists \(select 1 from public\.tutor_guardian_consents.*?end if;\s*', '');
  if n = d then raise exception 'approval function not changed'; end if;
  execute n;
end $$;

drop function public.guardian_submit_consent(text,text,text,text,text[]);
drop function public.guardian_invite_info(text);
drop function public.admin_create_guardian_invite(uuid);
drop table public.tutor_guardian_consents, public.tutor_guardian_invites;
drop function public.current_tutor_form_version();
alter table public.tutor_profiles drop column guardian_name, drop column guardian_email;
