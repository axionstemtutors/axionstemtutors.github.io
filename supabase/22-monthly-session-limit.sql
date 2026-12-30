-- Tutors are booked at most 2 sessions a month unless they choose more (up to 8).
alter table public.tutor_profiles add column max_per_month int not null default 2 check (max_per_month between 2 and 8);

create function public.tutor_is_full(p_tutor uuid, p_when timestamptz) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select (select count(*) from sessions where tutor_id = p_tutor and status in ('proposed','confirmed','reported','completed')
      and date_trunc('month', starts_at at time zone 'America/New_York') = date_trunc('month', p_when at time zone 'America/New_York'))
    >= (select max_per_month from tutor_profiles where id = p_tutor)
$$;
revoke all on function public.tutor_is_full(uuid, timestamptz) from public, anon, authenticated;

create function public.enforce_session_limit() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  if tutor_is_full(new.tutor_id, new.starts_at) then raise exception 'This tutor has reached their sessions for that month'; end if;
  return new;
end $$;
revoke all on function public.enforce_session_limit() from public, anon, authenticated;
create trigger enforce_session_limit before insert on public.sessions for each row execute function public.enforce_session_limit();

create function public.my_session_limit(p_new int default null) returns int
language plpgsql security definer set search_path to 'public' as $$
declare v int;
begin
  if p_new is not null then update tutor_profiles set max_per_month = p_new where id = auth.uid(); end if;
  select max_per_month into v from tutor_profiles where id = auth.uid();
  return v;
end $$;
revoke all on function public.my_session_limit(int) from public, anon;
grant execute on function public.my_session_limit(int) to authenticated;

do $$ begin
  execute replace(pg_get_functiondef('public.admin_match_options()'::regprocedure),
    'can_meet(c.parent_id, t.id)', 'can_meet(c.parent_id, t.id) and not tutor_is_full(t.id, s.starts_at)');
end $$;
