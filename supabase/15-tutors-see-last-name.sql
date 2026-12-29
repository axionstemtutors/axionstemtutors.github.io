-- Sessions show the child's first and last name, including to the assigned tutor.
do $$
declare d text; n text;
begin
  d := pg_get_functiondef('public.my_sessions'::regproc);
  n := replace(d, 'c.nickname, c.grade', 'nullif(concat_ws('' '', c.nickname, c.last_name), ''''), c.grade');
  if n = d then raise exception 'my_sessions not changed'; end if;
  execute n;
end $$;
-- The consent wording changed, so parents consent again.
create or replace function public.current_consent_version() returns text
language sql immutable as $$ select 'v7-2026-12'::text $$;
