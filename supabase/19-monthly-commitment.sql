-- Tutors commit to 2 sessions a month (or 4 offered days with nothing declined). Admins can pause and excuse.
alter table public.tutor_profiles add column if not exists paused boolean not null default false;
create table if not exists public.tutor_excused (
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  month date not null, primary key (tutor_id, month));
alter table public.tutor_excused enable row level security;
revoke all on public.tutor_excused from anon, authenticated;

create or replace function public.tutor_commitment(p_tutor uuid) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  with t as (select date_trunc('month', approved_at at time zone 'America/New_York') as a from tutor_profiles where id = p_tutor),
  cur as (select date_trunc('month', now() at time zone 'America/New_York') as m),
  months as (
    select g::date as month from t, cur, generate_series(t.a + interval '1 month', cur.m, interval '1 month') g
    union select m::date from cur),
  s as (
    select month,
      (select count(distinct (starts_at at time zone 'America/New_York')::date) from availability_slots
        where tutor_id = p_tutor and date_trunc('month', starts_at at time zone 'America/New_York')::date = month) as days,
      (select count(*) from sessions where tutor_id = p_tutor and status in ('reported','completed')
        and date_trunc('month', starts_at at time zone 'America/New_York')::date = month) as done,
      (select count(*) from sessions where tutor_id = p_tutor and status = 'declined'
        and date_trunc('month', starts_at at time zone 'America/New_York')::date = month) as declined,
      exists (select 1 from tutor_excused e where e.tutor_id = p_tutor and e.month = months.month) as excused
    from months),
  r as (select *, (done >= 2 or (days >= 4 and declined = 0)) as met from s),
  past as (select r.* from r, cur where r.month < cur.m::date and not r.excused)
  select jsonb_build_object(
    'days', (select days from r, cur where r.month = cur.m::date),
    'done', (select done from r, cur where r.month = cur.m::date),
    'counted', (select count(*) from past),
    'met', (select count(*) from past where met),
    'misses', (select count(*) from past where month > coalesce((select max(month) from past where met), '-infinity'::date)),
    'excused', (select coalesce(jsonb_agg(to_char(month, 'Mon')), '[]'::jsonb) from tutor_excused, cur
                 where tutor_id = p_tutor and month >= cur.m::date))
$$;
revoke all on function public.tutor_commitment(uuid) from public, anon, authenticated;

create or replace function public.my_commitment() returns jsonb
language sql stable security definer set search_path to 'public' as $$ select public.tutor_commitment(auth.uid()) $$;

create or replace function public.admin_set_tutor_paused(p_tutor uuid, p_paused boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  update tutor_profiles set paused = p_paused where id = p_tutor;
end $$;

create or replace function public.admin_excuse_tutor(p_tutor uuid, p_months_ahead int) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  insert into tutor_excused values (p_tutor,
    (date_trunc('month', now() at time zone 'America/New_York') + make_interval(months => p_months_ahead))::date)
  on conflict do nothing;
end $$;
revoke all on function public.my_commitment(), public.admin_set_tutor_paused(uuid,boolean), public.admin_excuse_tutor(uuid,int) from public, anon;
grant execute on function public.my_commitment(), public.admin_set_tutor_paused(uuid,boolean), public.admin_excuse_tutor(uuid,int) to authenticated;

do $$ begin
  execute replace(pg_get_functiondef('public.can_meet(uuid,uuid)'::regprocedure),
    'status = ''approved'')', 'status = ''approved'' and not paused)');
  execute replace(pg_get_functiondef('public.admin_people()'::regprocedure),
    '''school'', a.high_school,', '''school'', a.high_school, ''id'', t.id, ''paused'', t.paused, ''c'', public.tutor_commitment(t.id),');
end $$;
