-- Students can fill a tutor's monthly maximum at any point in the month.
create or replace function public.tutor_is_full(p_tutor uuid, p_when timestamptz) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select (select count(distinct starts_at) from sessions where tutor_id = p_tutor and starts_at <> p_when
      and status in ('proposed','confirmed','reported','completed')
      and date_trunc('month', starts_at at time zone 'America/New_York') = date_trunc('month', p_when at time zone 'America/New_York'))
    >= (select max_per_month from tutor_profiles where id = p_tutor) $$;

-- No daily limit. Still at most 2 open classes per grade level at overlapping times.
create or replace function public.limit_daily_classes() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  perform pg_advisory_xact_lock(hashtext('band' || new.band));
  if (select count(*) from availability_slots a where a.topic is not null and a.band = new.band
        and a.starts_at > new.starts_at - interval '60 minutes' and a.starts_at < new.starts_at + interval '60 minutes'
        and class_size(a.id) < 3 and (class_size(a.id) > 0 or a.starts_at > now() + interval '24 hours')) >= 2
  then raise exception 'Two classes for those grades are already offered at that time. Choose another time.'; end if;
  return new;
end $$;

-- "Finish early" is no longer needed.
revoke execute on function public.admin_allow_early(uuid, integer) from authenticated;
