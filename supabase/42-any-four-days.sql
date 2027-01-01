-- The commitment is teaching 2 classes, or offering classes on any 4 different days in the month.
do $do$
declare d text := pg_get_functiondef('public.tutor_commitment(uuid)'::regprocedure); n text;
begin
  n := replace(d, '(done >= 2 or (public.days_offered(p_tutor, month, false) >= 2 and public.days_offered(p_tutor, month, true) >= 2)) as met', '(done >= 2 or days >= 4) as met');
  if n = d then raise exception 'commitment not updated'; end if;
  execute n;
end $do$;
