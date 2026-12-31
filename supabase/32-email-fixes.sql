create or replace function public.email_on_safety() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare a record;
begin
  -- at most 5 safety alerts per admin in 24 hours, so the contact form cannot use up the daily email limit
  if new.topic = 'Safety concern' then
    for a in select id from profiles where role = 'admin' loop
      if (select count(*) from email_outbox o join auth.users u on u.email = o.to_email
            where u.id = a.id and o.key like 'safety-%' and o.created_at > now() - interval '24 hours') < 5 then
        perform queue_email('safety-' || new.id || '-' || a.id, a.id, 'Safety concern received', 'A safety concern was sent through the contact page. Read it on your dashboard: https://axionstemtutors.github.io/admin-dashboard.html');
      end if;
    end loop;
  end if;
  return new;
end $$;

create function public.email_on_approval() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare c children;
begin
  select * into c from children where id = new.child_id;
  perform queue_email('approved-' || c.id, c.parent_id, 'Your child is approved for classes',
    c.nickname || ' is approved. You can now join an open class on your classes page.');
  return new;
end $$;
revoke all on function public.email_on_approval() from public, anon, authenticated;
create trigger email_on_approval after insert on public.child_approvals for each row execute function public.email_on_approval();

do $$ begin
  execute replace(pg_get_functiondef('public.admin_dashboard()'::regprocedure), '''applications'',',
    '''emails_waiting'', (select count(*) from email_outbox where sent_at is null and created_at < now() - interval ''15 minutes''), ''applications'',');
end $$;
