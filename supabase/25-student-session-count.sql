-- Adds each student's session count to admin_people(). Run after 21.
do $$ begin
  execute replace(pg_get_functiondef('public.admin_people()'::regprocedure), '''parent'', p.full_name, ''email'', u.email,',
    '''parent'', p.full_name, ''email'', u.email, ''sessions'', (select count(*) from sessions s where s.child_id = k.id and s.status in (''proposed'',''confirmed'',''reported'',''completed'')),');
end $$;
