-- Signatures must match the name given at sign-up (ignoring capitals and extra spaces).
create or replace function public.same_name(a text, b text) returns boolean
language sql immutable as $$
  select coalesce(lower(regexp_replace(trim(a), '\s+', ' ', 'g')) = lower(regexp_replace(trim(b), '\s+', ' ', 'g')), false)
$$;

-- Account names are fixed after sign-up. Fix a typo in the Supabase table editor.
revoke update (full_name) on public.profiles from authenticated;

alter policy consents_insert_own on public.consents with check (
  parent_id = auth.uid() and form_version = public.current_consent_version()
  and exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'parent'
              and public.same_name(signed_name, p.full_name)));

do $$
declare d text; n text;
begin
  d := pg_get_functiondef('public.guardian_submit_consent(text,text,text,text,text[])'::regprocedure);
  n := replace(d, 'if p_relationship is null',
    'if not public.same_name(p_signed_name, (select guardian_name from public.tutor_profiles where id = inv.tutor_id)) then
    return jsonb_build_object(''ok'', false, ''error'', ''name'');
  end if;
  if p_relationship is null');
  if n = d then raise exception 'submit function not changed'; end if;
  execute n;

  d := pg_get_functiondef('public.guardian_invite_info(text)'::regprocedure);
  n := replace(d, '''version'', public.current_tutor_form_version());',
    '''version'', public.current_tutor_form_version(),
    ''guardian_name'', (select t.guardian_name from public.tutor_profiles t
       join public.tutor_guardian_invites i on i.tutor_id = t.id
      where i.token_hash = public.hash_token(p_token)));');
  if n = d then raise exception 'info function not changed'; end if;
  execute n;
end $$;
