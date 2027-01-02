create or replace function public.admin_past_classes() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $f$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  return coalesce((select jsonb_agg(to_jsonb(q) order by q.starts_at desc) from (
    select x.starts_at, t.full_name as tutor, x.subject, max(x.minutes) as minutes,
           jsonb_agg(concat_ws(' ', c.nickname, c.last_name)) as students
      from sessions x join profiles t on t.id = x.tutor_id join children c on c.id = x.child_id
     where x.status = 'completed' group by x.tutor_id, t.full_name, x.starts_at, x.subject
     order by x.starts_at desc limit 300) q), '[]'::jsonb);
end $f$;
revoke all on function public.admin_past_classes() from public, anon;
grant execute on function public.admin_past_classes() to authenticated;
