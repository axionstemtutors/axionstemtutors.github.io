-- Run once, AFTER scripts 04 to 06. New consent wording (recording and hours), so earlier consents must be given again.
begin;
create or replace function public.current_consent_version() returns text
language sql immutable as $$ select 'v2-2026-12'::text $$;
create or replace function public.current_tutor_form_version() returns text
language sql immutable as $$ select 'tv4-2026-12'::text $$;
commit;
