-- The parent approval email no longer links a video.
create or replace function public.email_on_approval() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare c children;
begin
  select * into c from children where id = new.child_id;
  perform queue_email('approved-' || c.id, c.parent_id, 'Your child is approved for classes',
    c.nickname || ' is approved. You can now join an open class on your classes page.');
  return new;
end $$;
