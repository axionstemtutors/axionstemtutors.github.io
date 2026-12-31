-- Tell the tutor when an empty class is closed because their limit is reached.
do $do$
declare d text := pg_get_functiondef('public.my_classes()'::regprocedure); n text;
begin
  n := replace(d, '''band'', a.band,', '''band'', a.band, ''closed'', class_size(a.id) = 0 and public.tutor_is_full(a.tutor_id, a.starts_at),');
  if n = d then raise exception 'my_classes not updated'; end if;
  execute n;
end $do$;
