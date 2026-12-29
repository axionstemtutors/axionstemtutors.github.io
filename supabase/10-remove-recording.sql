-- Run once, after 09. Removes session recording. Consent wording changed, so earlier consents must be given again.
begin;
select cron.unschedule(jobid) from cron.job where jobname = 'daily-cleanup';
drop policy if exists "recording upload" on storage.objects;
drop policy if exists "recording admin read" on storage.objects;
drop policy if exists "recording admin delete" on storage.objects;
drop function if exists public.can_record(text), public.admin_recording_sessions(), public.admin_keep_recording(uuid,boolean);
alter table public.sessions drop column if exists keep_recording;
revoke select (id) on public.sessions from service_role;

create or replace function public.current_consent_version() returns text
language sql immutable as $$ select 'v5-2026-12'::text $$;
create or replace function public.current_tutor_form_version() returns text
language sql immutable as $$ select 'tv7-2026-12'::text $$;

-- Drop 'recording' from the required consents in the functions that check them.
do $$
declare f record; d text;
begin
  for f in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('has_required_consents','can_meet','guardian_submit_consent')
  loop
    d := pg_get_functiondef(f.oid);
    d := replace(d, '''recording'',', '');
    d := replace(d, ') = 5', ') = 4');
    execute d;
  end loop;
end $$;
commit;
