-- 3 contact messages per email address per day (Eastern). Safety concerns are counted separately
-- so other messages can never block one. The site-wide hourly cap stays.
create or replace function public.limit_contact_messages() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  perform pg_advisory_xact_lock(hashtext(lower(new.email)));
  if (select count(*) from contact_messages where lower(email) = lower(new.email)
        and (topic = 'Safety concern') is not distinct from (new.topic = 'Safety concern')
        and (created_at at time zone 'America/New_York')::date = (now() at time zone 'America/New_York')::date) >= 3
     or (select count(*) from contact_messages where created_at > now() - interval '1 hour') >= 40
  then raise exception 'Too many messages'; end if;
  return new;
end $$;
