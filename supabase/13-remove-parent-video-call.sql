-- Parents can add children once they have given the required consents. No video call.
create or replace function public.parent_is_ready(p uuid) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select case when p = auth.uid() or public.is_admin() then public.has_required_consents(p) else false end
$$;

create or replace function public.can_meet(p_parent uuid, p_tutor uuid) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select (select count(*) from (
          select distinct on (consent_type) consent_type, granted from consents
           where parent_id = p_parent and form_version = current_consent_version()
           order by consent_type, created_at desc) t
         where granted and consent_type in ('data_collection','video_audio','tutor_volunteers','service_providers')) = 4
    and exists (select 1 from tutor_profiles where id = p_tutor and status = 'approved')
$$;

drop function public.admin_set_parent_verification(uuid,text,text);
drop table public.parent_verifications;
