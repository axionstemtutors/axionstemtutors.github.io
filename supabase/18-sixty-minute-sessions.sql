-- Sessions are 60 minutes (was 80). Run after 06-matching-sessions.sql.
do $$ declare r record; begin
  for r in select p.oid from pg_proc p join pg_namespace s on s.oid=p.pronamespace
    where s.nspname='public' and p.proname in ('admin_match_options','admin_propose_session') loop
    execute replace(pg_get_functiondef(r.oid), '80 minutes', '60 minutes');
  end loop;
end $$;
