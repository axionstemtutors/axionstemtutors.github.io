-- Spread classes over the month (Eastern time). Halves are days 1-15 and 16 to the end.
-- 1. Students can fill only half of a tutor's monthly maximum in each half.
create or replace function public.tutor_is_full(p_tutor uuid, p_when timestamptz) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select count(*) >= m.max_per_month
      or count(*) filter (where (extract(day from d.l) <= 15) = (extract(day from p_when at time zone 'America/New_York') <= 15))
         >= ceil(m.max_per_month / 2.0)
    from (select max_per_month from tutor_profiles where id = p_tutor) m
    left join (select distinct starts_at, starts_at at time zone 'America/New_York' as l from sessions
                where tutor_id = p_tutor and starts_at <> p_when and status in ('proposed','confirmed','reported','completed')
                  and date_trunc('month', starts_at at time zone 'America/New_York') = date_trunc('month', p_when at time zone 'America/New_York')) d on true
   where d.starts_at is not null or true
   group by m.max_per_month
$$;

-- 2. The commitment is met by teaching 2 classes, or offering 2 different days in each half.
create or replace function public.days_offered(p_tutor uuid, p_month date, p_second boolean) returns integer
language sql stable security definer set search_path to 'public' as $$
  select count(distinct (starts_at at time zone 'America/New_York')::date)::int from availability_slots
   where tutor_id = p_tutor and date_trunc('month', starts_at at time zone 'America/New_York')::date = p_month
     and (extract(day from starts_at at time zone 'America/New_York') > 15) = p_second
$$;
revoke all on function public.days_offered(uuid, date, boolean) from public, anon, authenticated;

do $do$
declare d text := pg_get_functiondef('public.tutor_commitment(uuid)'::regprocedure); n text;
begin
  n := replace(d, '(done >= 2 or days >= 4) as met',
    '(done >= 2 or (public.days_offered(p_tutor, month, false) >= 2 and public.days_offered(p_tutor, month, true) >= 2)) as met');
  n := replace(n, '''counted'', (select count(*) from past),',
    '''halves'', (select jsonb_agg(jsonb_build_object(''month'', to_char(x, ''FMMonth''), ''first'', public.days_offered(p_tutor, x::date, false), ''second'', public.days_offered(p_tutor, x::date, true)) order by x) from cur, generate_series(cur.m, cur.m + interval ''1 month'', interval ''1 month'') x),
    ''counted'', (select count(*) from past),');
  if position('days_offered(p_tutor, month' in n) = 0 or position('''halves''' in n) = 0 then raise exception 'commitment not updated'; end if;
  execute n;
end $do$;

-- 3. At most 2 open classes per grade level at overlapping times.
create or replace function public.limit_daily_classes() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  perform pg_advisory_xact_lock(hashtext(new.tutor_id::text));
  perform pg_advisory_xact_lock(hashtext('band' || new.band));
  if (select count(*) from availability_slots a where a.tutor_id = new.tutor_id and a.topic is not null
        and (a.starts_at at time zone 'America/New_York')::date = (new.starts_at at time zone 'America/New_York')::date) >= 2
  then raise exception 'You can offer at most 2 classes on one day. Choose another day.'; end if;
  if (select count(*) from availability_slots a where a.topic is not null and a.band = new.band
        and a.starts_at > new.starts_at - interval '60 minutes' and a.starts_at < new.starts_at + interval '60 minutes'
        and class_size(a.id) < 3 and (class_size(a.id) > 0 or a.starts_at > now() + interval '24 hours')) >= 2
  then raise exception 'Two classes for those grades are already offered at that time. Choose another time.'; end if;
  return new;
end $$;

-- Stop two parents filling the same tutor's half at the same moment.
do $do$
declare d text := pg_get_functiondef('public.join_class(uuid,uuid)'::regprocedure); n text;
begin
  n := replace(d, 'if not exists (select 1 from open_classes()',
    'perform pg_advisory_xact_lock(hashtext((select tutor_id::text from availability_slots where id = p_slot)));
  if not exists (select 1 from open_classes()');
  if n = d then raise exception 'join_class not updated'; end if;
  execute n;
end $do$;

create or replace function public.tutor_is_full(p_tutor uuid, p_when timestamptz) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select count(d.l) >= m.max_per_month
      or count(d.l) filter (where (extract(day from d.l) <= 15) = (extract(day from p_when at time zone 'America/New_York') <= 15))
         >= ceil(m.max_per_month / 2.0)
    from (select max_per_month from tutor_profiles where id = p_tutor) m
    left join (select distinct starts_at at time zone 'America/New_York' as l from sessions
                where tutor_id = p_tutor and starts_at <> p_when and status in ('proposed','confirmed','reported','completed')
                  and date_trunc('month', starts_at at time zone 'America/New_York') = date_trunc('month', p_when at time zone 'America/New_York')) d on true
   group by m.max_per_month
$$;
