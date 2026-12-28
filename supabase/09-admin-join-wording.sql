-- Run once, after 08. The consent forms now say admins may join sessions, so earlier consents must be given again.
begin;
create or replace function public.current_consent_version() returns text
language sql immutable as $$ select 'v4-2026-12'::text $$;
create or replace function public.current_tutor_form_version() returns text
language sql immutable as $$ select 'tv6-2026-12'::text $$;
commit;
