-- A tutor can offer at most 3 classes in one week (Monday to Sunday, Eastern).
do $do$
declare d text := pg_get_functiondef('public.limit_daily_classes()'::regprocedure); n text;
begin
  n := regexp_replace(d, '\mbegin\M', 'begin
  perform pg_advisory_xact_lock(hashtext(new.tutor_id::text));
  if (select count(*) from availability_slots a where a.tutor_id = new.tutor_id and a.topic is not null
        and week_of(a.starts_at) = week_of(new.starts_at)) >= 3
  then raise exception ''You can offer at most 3 classes in one week. Choose another week.''; end if;');
  if n = d then raise exception 'trigger not updated'; end if;
  execute n;
end $do$;
