-- Run once in Supabase > SQL Editor.
begin;
-- Remove permissions that website users never need
revoke truncate, references, trigger on all tables in schema public from anon, authenticated;

-- Parents can't set their own consent timestamps
revoke insert on public.consents from authenticated;
grant insert (parent_id, consent_type, granted, form_version, signed_name)
  on public.consents to authenticated;

-- Users can change only their name on their profile
revoke update on public.profiles from authenticated;
grant update (full_name) on public.profiles to authenticated;

-- Tutor approval must go through the function that checks guardian consent
revoke update on public.tutor_profiles from authenticated;
commit;
