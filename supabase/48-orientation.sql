-- Orientation: tutors on the 1st and 3rd Saturday, parents on the 1st and 3rd Sunday, 11:00 AM Eastern.
-- Tutors cannot create classes until an admin marks them as done.
create table public.orientation_rooms (who text primary key check (who in ('tutor','parent')), room text not null);
insert into public.orientation_rooms values ('tutor', 'AxionTutorOrientation-' || replace(gen_random_uuid()::text, '-', '')),
  ('parent', 'AxionParentOrientation-' || replace(gen_random_uuid()::text, '-', ''));
alter table public.orientation_rooms enable row level security;
revoke all on public.orientation_rooms from anon, authenticated;

alter table public.tutor_profiles add column oriented boolean not null default false;
-- tutors approved before orientation existed are counted as done
update public.tutor_profiles set oriented = true where status = 'approved';
revoke update (oriented) on public.tutor_profiles from anon, authenticated;

create function public.next_orientation(p_who text) returns timestamptz
language sql stable security definer set search_path to 'public' as $$
  select min((d::date + time '11:00') at time zone 'America/New_York')
    from generate_series((now() at time zone 'America/New_York')::date, (now() at time zone 'America/New_York')::date + 45, interval '1 day') d
   where extract(dow from d) = case when p_who = 'tutor' then 6 else 0 end
     and (extract(day from d) between 1 and 7 or extract(day from d) between 15 and 21)
     and (d::date + time '11:00') at time zone 'America/New_York' > now() $$;
revoke all on function public.next_orientation(text) from public, anon, authenticated;

create function public.orientation_info() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
declare me profiles;
begin
  select * into me from profiles where id = auth.uid();
  if me.id is null then raise exception 'Not allowed'; end if;
  if me.role = 'admin' then
    return (select jsonb_object_agg(who, jsonb_build_object('next', next_orientation(who), 'room', room)) from orientation_rooms);
  end if;
  return (select jsonb_build_object('done', coalesce((select oriented from tutor_profiles where id = me.id), false),
            'next', next_orientation(who), 'room', room) from orientation_rooms where who = case when me.role = 'tutor' then 'tutor' else 'parent' end);
end $$;

create function public.admin_set_oriented(p_tutor uuid, p_done boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  update tutor_profiles set oriented = p_done where id = p_tutor;
end $$;
revoke all on function public.orientation_info(), public.admin_set_oriented(uuid, boolean) from public, anon;
grant execute on function public.orientation_info(), public.admin_set_oriented(uuid, boolean) to authenticated;

create function public.require_orientation() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  if new.topic is not null and not exists (select 1 from tutor_profiles where id = new.tutor_id and oriented)
  then raise exception 'Please complete tutor orientation before creating classes'; end if;
  return new;
end $$;
revoke all on function public.require_orientation() from public, anon, authenticated;
create trigger require_orientation before insert on public.availability_slots for each row execute function public.require_orientation();

create function public.email_tutor_orientation() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  if new.status = 'approved' and old.status is distinct from 'approved' and not new.oriented then
    perform queue_email('orient-' || new.id, new.id, 'Your tutor orientation',
      'You are approved! Before you create classes, please join tutor orientation on ' || eastern_text(next_orientation('tutor'))
      || ': https://meet.jit.si/' || (select room from orientation_rooms where who = 'tutor')
      || chr(10) || 'If you cannot make it, join the next one (1st or 3rd Saturday, 11 AM Eastern).');
  end if;
  return new;
end $$;
revoke all on function public.email_tutor_orientation() from public, anon, authenticated;
create trigger email_tutor_orientation after update of status on public.tutor_profiles for each row execute function public.email_tutor_orientation();

create or replace function public.email_on_approval() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare c children;
begin
  select * into c from children where id = new.child_id;
  perform queue_email('approved-' || c.id, c.parent_id, 'Your child is approved for classes',
    c.nickname || ' is approved. You can now join an open class on your classes page.' || chr(10) || chr(10)
    || 'We also recommend our parent orientation on ' || eastern_text(next_orientation('parent'))
    || ': https://meet.jit.si/' || (select room from orientation_rooms where who = 'parent'));
  return new;
end $$;

do $do$
declare d text := pg_get_functiondef('public.admin_people()'::regprocedure); n text;
begin
  n := replace(d, '''paused'', t.paused,', '''paused'', t.paused, ''oriented'', t.oriented,');
  if n = d then raise exception 'admin_people not updated'; end if;
  execute n;
end $do$;
