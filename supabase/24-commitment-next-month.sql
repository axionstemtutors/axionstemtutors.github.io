-- Adds next month's offered days and bookings to tutor_commitment(). Run after 19.
do $$ begin
  execute replace(pg_get_functiondef('public.tutor_commitment(uuid)'::regprocedure), '''counted'',',
  '''next_days'', (select count(distinct (starts_at at time zone ''America/New_York'')::date) from availability_slots, cur where tutor_id = p_tutor and date_trunc(''month'', starts_at at time zone ''America/New_York'') = cur.m + interval ''1 month''),
    ''next_done'', (select count(*) from sessions, cur where tutor_id = p_tutor and status in (''proposed'',''confirmed'') and date_trunc(''month'', starts_at at time zone ''America/New_York'') = cur.m + interval ''1 month''),
    ''counted'',');
end $$;
