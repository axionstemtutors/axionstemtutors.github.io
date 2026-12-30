-- Adds the parent's public sharing answer to admin_people(). Run after 19.
do $$ begin
  execute replace(pg_get_functiondef('public.admin_people()'::regprocedure), '''children'', coalesce',
    '''public'', (select granted from consents where parent_id = p.id and form_version = current_consent_version() and consent_type = ''public_first_name'' order by created_at desc limit 1), ''children'', coalesce');
end $$;
