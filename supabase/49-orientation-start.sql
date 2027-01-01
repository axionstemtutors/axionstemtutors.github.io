-- First orientations are in the third week of January 2027.
do $do$ declare d text := pg_get_functiondef('public.next_orientation(text)'::regprocedure);
begin execute replace(d, 'where extract(dow from d)', 'where d::date >= date ''2027-01-15'' and extract(dow from d)'); end $do$;
