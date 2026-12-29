-- One admin-only list of tutors, parents and students, with volunteer hours.
create or replace function public.admin_people() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.is_admin() then raise exception 'Not allowed'; end if;
  return jsonb_build_object(
    'tutors', coalesce((select jsonb_agg(jsonb_build_object(
        'name', p.full_name, 'email', u.email, 'grade', t.grade, 'subjects', t.subjects, 'status', t.status,
        'school', a.high_school,
        'approved', coalesce((select sum(minutes) from sessions s where s.tutor_id = t.id and s.status = 'completed'), 0),
        'waiting', coalesce((select sum(minutes) from sessions s where s.tutor_id = t.id and s.status = 'reported'), 0)
      ) order by p.full_name)
      from tutor_profiles t join profiles p on p.id = t.id and p.role = 'tutor'
      join auth.users u on u.id = t.id left join tutor_applications a on a.tutor_id = t.id), '[]'::jsonb),
    'parents', coalesce((select jsonb_agg(jsonb_build_object(
        'name', p.full_name, 'email', u.email,
        'consent', (select count(*) from (select distinct on (consent_type) consent_type, granted from consents
             where parent_id = p.id and form_version = current_consent_version()
             order by consent_type, created_at desc) c
           where granted and consent_type in ('data_collection','video_audio','tutor_volunteers','service_providers')) = 4,
        'children', coalesce((select jsonb_agg(concat_ws(' ', k.nickname, k.last_name) order by k.created_at)
             from children k where k.parent_id = p.id), '[]'::jsonb)
      ) order by p.full_name)
      from profiles p join auth.users u on u.id = p.id where p.role = 'parent'), '[]'::jsonb),
    'students', coalesce((select jsonb_agg(jsonb_build_object(
        'name', concat_ws(' ', k.nickname, k.last_name), 'grade', k.grade, 'subjects', k.subjects,
        'parent', p.full_name, 'email', u.email,
        'tutors', coalesce((select jsonb_agg(distinct tp.full_name) from sessions s join profiles tp on tp.id = s.tutor_id
             where s.child_id = k.id and s.status in ('confirmed','reported','completed')), '[]'::jsonb),
        'minutes', coalesce((select sum(minutes) from sessions s where s.child_id = k.id and s.status = 'completed'), 0)
      ) order by k.nickname, k.last_name)
      from children k join profiles p on p.id = k.parent_id join auth.users u on u.id = p.id), '[]'::jsonb));
end $$;
revoke all on function public.admin_people() from public, anon;
grant execute on function public.admin_people() to authenticated;
