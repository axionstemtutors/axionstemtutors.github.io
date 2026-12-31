-- An admin can let a tutor fill their whole monthly maximum in either half, one month at a time.
create table public.tutor_early (tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  month date not null, primary key (tutor_id, month));
alter table public.tutor_early enable row level security;
revoke all on public.tutor_early from anon, authenticated;

create function public.admin_allow_early(p_tutor uuid, p_months_ahead integer) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  insert into tutor_early values (p_tutor,
    (date_trunc('month', now() at time zone 'America/New_York') + make_interval(months => p_months_ahead))::date)
  on conflict do nothing;
end $$;
revoke all on function public.admin_allow_early(uuid, integer) from public, anon;
grant execute on function public.admin_allow_early(uuid, integer) to authenticated;

do $do$
declare d text; n text;
begin
  d := pg_get_functiondef('public.tutor_is_full(uuid,timestamptz)'::regprocedure);
  n := replace(d, 'or count(d.l) filter', 'or not exists (select 1 from tutor_early e where e.tutor_id = p_tutor
        and e.month = date_trunc(''month'', p_when at time zone ''America/New_York'')::date)
      and count(d.l) filter');
  if n = d then raise exception 'tutor_is_full not updated'; end if;
  execute n;

  d := pg_get_functiondef('public.admin_clear_tutor(uuid)'::regprocedure);
  n := replace(d, 'delete from tutor_excused', 'delete from tutor_early where tutor_id = p_tutor
    and month >= date_trunc(''month'', now() at time zone ''America/New_York'')::date;
  delete from tutor_excused');
  if n = d then raise exception 'admin_clear_tutor not updated'; end if;
  execute n;

  d := pg_get_functiondef('public.tutor_commitment(uuid)'::regprocedure);
  n := replace(d, '''counted'', (select count(*) from past),', '''early'', (select coalesce(jsonb_agg(to_char(month, ''Mon'') order by month), ''[]''::jsonb) from tutor_early, cur
                 where tutor_id = p_tutor and month >= cur.m::date),
    ''counted'', (select count(*) from past),');
  if n = d then raise exception 'tutor_commitment not updated'; end if;
  execute n;
end $do$;
