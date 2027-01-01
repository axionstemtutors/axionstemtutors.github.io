-- Tell admins when a child is waiting for approval, at most one email per admin per day.
create function public.email_on_new_child() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare a record;
begin
  for a in select id from profiles where role = 'admin' loop
    perform queue_email('child-' || (now() at time zone 'America/New_York')::date || '-' || a.id, a.id, 'A new student is waiting for approval',
      'A parent added a child. Approve them here: https://axionstemtutors.github.io/admin-matching.html');
  end loop;
  return new;
end $$;
revoke all on function public.email_on_new_child() from public, anon, authenticated;
create trigger email_on_new_child after insert on public.children for each row execute function public.email_on_new_child();
