create function public.my_pending_children() returns table(child_id uuid, child_name text)
language sql stable security definer set search_path to 'public' as $$
  select c.id, c.nickname from children c where c.parent_id = auth.uid()
     and not exists (select 1 from child_approvals k where k.child_id = c.id) order by c.created_at $$;
revoke all on function public.my_pending_children() from public, anon;
grant execute on function public.my_pending_children() to authenticated;
