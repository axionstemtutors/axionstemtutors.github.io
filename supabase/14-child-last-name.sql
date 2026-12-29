-- Children now have a required last name. Only the parent and admins can read it.
alter table public.children add column last_name text;
alter table public.children add constraint children_last_name_check
  check (last_name is not null and char_length(trim(last_name)) between 1 and 50 and last_name !~ '[0-9@]') not valid;
grant select (last_name), insert (last_name), update (last_name) on public.children to authenticated;
-- The consent wording changed, so parents consent again.
create or replace function public.current_consent_version() returns text
language sql immutable as $$ select 'v6-2026-12'::text $$;
