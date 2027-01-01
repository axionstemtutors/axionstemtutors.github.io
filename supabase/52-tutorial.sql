-- A short on-page tutorial replaces the quiz. Tutors dismiss it themselves; nothing is enforced.
drop trigger require_orientation on public.availability_slots;
revoke execute on function public.finish_orientation(integer[]) from authenticated;

create function public.finish_tutorial() returns void
language sql security definer set search_path to 'public' as $$
  update tutor_profiles set oriented = true where id = auth.uid() and status = 'approved' $$;
revoke all on function public.finish_tutorial() from public, anon;
grant execute on function public.finish_tutorial() to authenticated;

create or replace function public.email_tutor_orientation() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  if new.status = 'approved' and old.status is distinct from 'approved' then
    perform queue_email('orient-' || new.id, new.id, 'You are approved as a tutor',
      'You are approved! Open your classes page for a short tutorial, then create your first class.');
  end if;
  return new;
end $$;
