-- Orientation is a video, not a live session. Tutors answer 4 questions afterwards.
-- The requirement starts once an admin has added the tutor video link.
create table public.orientation_videos (who text primary key check (who in ('tutor','parent')), url text);
insert into public.orientation_videos values ('tutor', null), ('parent', null);
alter table public.orientation_videos enable row level security;
revoke all on public.orientation_videos from anon, authenticated;

create function public.admin_set_video(p_who text, p_url text) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  if coalesce(p_url, '') <> '' and p_url !~ '^https://(www\.)?(youtube\.com|youtu\.be)/\S+$' then raise exception 'Use a YouTube link'; end if;
  update orientation_videos set url = nullif(p_url, '') where who = p_who;
end $$;

create or replace function public.orientation_info() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
declare me profiles;
begin
  select * into me from profiles where id = auth.uid();
  if me.id is null then raise exception 'Not allowed'; end if;
  if me.role = 'admin' then return (select jsonb_object_agg(who, url) from orientation_videos); end if;
  return jsonb_build_object(
    'url', (select url from orientation_videos where who = case when me.role = 'tutor' then 'tutor' else 'parent' end),
    'done', coalesce((select oriented from tutor_profiles where id = me.id), false)
            or exists (select 1 from orientation_excused e where e.tutor_id = me.id));
end $$;

create function public.finish_orientation(p_answers integer[]) returns boolean
language plpgsql security definer set search_path to 'public' as $$
begin
  if p_answers is distinct from array[2,1,3,2] then return false; end if;
  update tutor_profiles set oriented = true where id = auth.uid() and status = 'approved'
    and exists (select 1 from orientation_videos where who = 'tutor' and url is not null);
  return found;
end $$;
revoke all on function public.admin_set_video(text, text), public.finish_orientation(integer[]) from public, anon;
grant execute on function public.admin_set_video(text, text), public.finish_orientation(integer[]) to authenticated;

create or replace function public.require_orientation() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  if new.topic is not null and exists (select 1 from orientation_videos where who = 'tutor' and url is not null)
     and not exists (select 1 from tutor_profiles where id = new.tutor_id and (oriented
       or exists (select 1 from orientation_excused e where e.tutor_id = new.tutor_id)))
  then raise exception 'Please watch the orientation video before creating classes'; end if;
  return new;
end $$;

create or replace function public.email_tutor_orientation() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  if new.status = 'approved' and old.status is distinct from 'approved' then
    perform queue_email('orient-' || new.id, new.id, 'You are approved as a tutor',
      'You are approved! Open your classes page to watch the short orientation video and start creating classes.');
  end if;
  return new;
end $$;

create or replace function public.email_on_approval() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare c children; v text;
begin
  select * into c from children where id = new.child_id;
  select url into v from orientation_videos where who = 'parent';
  perform queue_email('approved-' || c.id, c.parent_id, 'Your child is approved for classes',
    c.nickname || ' is approved. You can now join an open class on your classes page.'
    || coalesce(chr(10) || chr(10) || 'New here? Watch our short parent video: ' || v, ''));
  return new;
end $$;
