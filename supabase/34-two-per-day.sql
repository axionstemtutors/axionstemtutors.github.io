-- A tutor can offer at most 2 classes on one day (Eastern time).
create or replace function public.limit_daily_classes() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  perform pg_advisory_xact_lock(hashtext(new.tutor_id::text));
  if (select count(*) from availability_slots a where a.tutor_id = new.tutor_id and a.topic is not null
        and (a.starts_at at time zone 'America/New_York')::date = (new.starts_at at time zone 'America/New_York')::date) >= 2
  then raise exception 'You can offer at most 2 classes on one day. Choose another day.'; end if;
  return new;
end $$;
revoke all on function public.limit_daily_classes() from public, anon, authenticated;
create trigger limit_daily_classes before insert on public.availability_slots
  for each row execute function public.limit_daily_classes();
