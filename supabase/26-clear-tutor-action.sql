-- "None" in the admin tutor menu: unpause and remove current and future excused months.
create function public.admin_clear_tutor(p_tutor uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  update tutor_profiles set paused = false where id = p_tutor;
  delete from tutor_excused where tutor_id = p_tutor
    and month >= date_trunc('month', now() at time zone 'America/New_York')::date;
end $$;
revoke all on function public.admin_clear_tutor(uuid) from public, anon;
grant execute on function public.admin_clear_tutor(uuid) to authenticated;
