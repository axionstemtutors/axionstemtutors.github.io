-- Parents no longer get an email when they join a class (they still get the reminder).
do $do$ declare d text := pg_get_functiondef('public.email_on_session()'::regprocedure);
begin execute regexp_replace(d, '\n\s*perform queue_email\(''join-p-''[^\n]*', E'\n    null;'); end $do$;
