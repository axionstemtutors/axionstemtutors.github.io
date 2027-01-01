-- Admins can excuse a tutor from orientation. Kept in its own table so only admin functions show it.
create table public.orientation_excused (tutor_id uuid primary key references public.tutor_profiles(id) on delete cascade);
alter table public.orientation_excused enable row level security;
revoke all on public.orientation_excused from anon, authenticated;

create function public.admin_excuse_orientation(p_tutor uuid, p_excused boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  if p_excused then insert into orientation_excused values (p_tutor) on conflict do nothing;
  else delete from orientation_excused where tutor_id = p_tutor; end if;
end $$;
revoke all on function public.admin_excuse_orientation(uuid, boolean) from public, anon;
grant execute on function public.admin_excuse_orientation(uuid, boolean) to authenticated;

do $do$
declare d text; n text;
begin
  d := pg_get_functiondef('public.require_orientation()'::regprocedure);
  n := replace(d, 'and oriented)', 'and (oriented or exists (select 1 from orientation_excused e where e.tutor_id = new.tutor_id)))');
  if n = d then raise exception 'gate not updated'; end if;
  execute n;
  d := pg_get_functiondef('public.orientation_info()'::regprocedure);
  n := replace(d, 'where id = me.id), false),', 'where id = me.id), false) or exists (select 1 from orientation_excused e where e.tutor_id = me.id),');
  if n = d then raise exception 'info not updated'; end if;
  execute n;
  d := pg_get_functiondef('public.admin_people()'::regprocedure);
  n := replace(d, '''oriented'', t.oriented,', '''oriented'', t.oriented, ''orientation_excused'', exists (select 1 from orientation_excused e where e.tutor_id = t.id),');
  if n = d then raise exception 'admin_people not updated'; end if;
  execute n;
end $do$;
