-- A class is an availability_slots row with a topic. Each student in it has one sessions row.
alter table public.availability_slots add column topic text, add column band text check (band in ('2-3','4','5-6')),
  add column room text not null default ('axion-' || replace(gen_random_uuid()::text, '-', ''));
revoke insert, delete on public.availability_slots from anon, authenticated;
alter table public.sessions add column slot_id uuid references public.availability_slots(id) on delete set null, add column topic text;
alter table public.sessions drop constraint sessions_tutor_id_tstzrange_excl;
alter table public.sessions add constraint sessions_tutor_class_excl exclude using gist
  (tutor_id with =, slot_id with <>, tstzrange(starts_at, ends_at) with &&) where (status in ('proposed','confirmed'));

create table public.child_approvals (child_id uuid primary key references public.children(id) on delete cascade, approved_at timestamptz not null default now());
alter table public.child_approvals enable row level security;
revoke all on public.child_approvals from anon, authenticated;

create function public.class_topics() returns jsonb language sql immutable as $$ select '{
 "Math":{"2-3":["Addition and subtraction","Place value","Intro to multiplication","Time and money","Shapes"],
   "4":["Multiplication","Long division","Fractions","Area and perimeter","Word problems"],
   "5-6":["Fractions","Decimals and percents","Ratios","Intro to algebra","Geometry and volume"]},
 "Science":{"2-3":["Animals","Plants","Weather","Matter","Earth and sky"],
   "4":["Energy","Life cycles","Rocks and landforms","Waves","Human body"],
   "5-6":["Cells","Ecosystems","Forces and motion","Solar system","Chemistry basics"]},
 "Computer science":{"2-3":["Scratch basics","Patterns and sequences","Online safety"],
   "4":["Scratch loops","Scratch events","Simple games"],
   "5-6":["Scratch games","Intro to Python","Problem solving"]}}'::jsonb $$;

create function public.week_of(t timestamptz) returns date language sql stable as $$ select date_trunc('week', t at time zone 'America/New_York')::date $$;

create function public.class_size(p_slot uuid) returns int language sql stable security definer set search_path to 'public' as $$
  select count(*)::int from sessions where slot_id = p_slot and status in ('confirmed','reported','completed') $$;

-- Full = the tutor already has their monthly number of classes with students, not counting the class at p_when.
create or replace function public.tutor_is_full(p_tutor uuid, p_when timestamptz) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select (select count(distinct starts_at) from sessions where tutor_id = p_tutor and starts_at <> p_when
      and status in ('proposed','confirmed','reported','completed')
      and date_trunc('month', starts_at at time zone 'America/New_York') = date_trunc('month', p_when at time zone 'America/New_York'))
    >= (select max_per_month from tutor_profiles where id = p_tutor) $$;

create function public.create_class(p_starts timestamptz, p_subject text, p_topic text, p_band text) returns void
language plpgsql security definer set search_path to 'public' as $$
declare l timestamp := p_starts at time zone 'America/New_York'; mins int; lo int;
begin
  perform pg_advisory_xact_lock(hashtext(coalesce(p_subject,'') || coalesce(p_topic,'') || coalesce(p_band,'')));
  if not exists (select 1 from tutor_profiles where id = auth.uid() and status = 'approved' and not paused and p_subject = any(subjects))
  then raise exception 'You can only create classes in your approved subjects'; end if;
  if not coalesce((class_topics() -> p_subject -> p_band) ? p_topic, false) then raise exception 'Choose a topic from the list'; end if;
  mins := extract(hour from l)::int * 60 + extract(minute from l)::int;
  lo := case when extract(isodow from l) >= 6 then 540 else 960 end;
  if mins < lo or mins > 1140 or mins % 30 <> 0 then raise exception 'Weekdays start 4 to 7 PM, weekends 9 AM to 7 PM Eastern'; end if;
  if p_starts < now() + interval '3 days' or p_starts > now() + interval '70 days'
  then raise exception 'Choose a date at least 3 days ahead and within 10 weeks'; end if;
  if exists (select 1 from availability_slots where tutor_id = auth.uid() and topic is not null
       and starts_at > p_starts - interval '60 minutes' and starts_at < p_starts + interval '60 minutes')
  then raise exception 'You already have a class at that time'; end if;
  if (select count(*) from availability_slots a where a.topic = p_topic and a.band = p_band and a.subject = p_subject
        and week_of(a.starts_at) = week_of(p_starts) and class_size(a.id) < 3 and not tutor_is_full(a.tutor_id, a.starts_at)
        and (class_size(a.id) > 0 or a.starts_at > now() + interval '24 hours')) >= 2
  then raise exception 'That topic already has 2 open classes that week. Choose another topic or week.'; end if;
  if exists (select 1 from availability_slots a where a.topic = p_topic and a.band = p_band and a.subject = p_subject
        and (a.starts_at at time zone 'America/New_York')::date = l::date and class_size(a.id) < 3
        and (class_size(a.id) > 0 or a.starts_at > now() + interval '24 hours'))
  then raise exception 'That topic already has an open class that day. Choose another day.'; end if;
  insert into availability_slots (tutor_id, starts_at, subject, topic, band) values (auth.uid(), p_starts, p_subject, p_topic, p_band);
end $$;

create function public.remove_class(p_slot uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not exists (select 1 from availability_slots where id = p_slot and (tutor_id = auth.uid() or is_admin())) then raise exception 'Not allowed'; end if;
  update sessions set status = 'cancelled', room = null where slot_id = p_slot and status in ('proposed','confirmed');
  delete from availability_slots where id = p_slot;
end $$;

create function public.open_classes()
returns table (slot_id uuid, starts_at timestamptz, subject text, topic text, tutor_name text, child_id uuid, child_name text, seats_left int)
language sql stable security definer set search_path to 'public' as $$
  select s.id, s.starts_at, s.subject, s.topic, short_name(p.full_name), c.id, c.nickname, 3 - class_size(s.id)
    from availability_slots s
    join tutor_profiles t on t.id = s.tutor_id and not t.paused
    join profiles p on p.id = t.id
    join children c on c.parent_id = auth.uid() and s.subject = any(c.subjects)
         and s.band = case when c.grade <= 3 then '2-3' when c.grade = 4 then '4' else '5-6' end
    join child_approvals ok on ok.child_id = c.id
   where s.topic is not null and s.subject = any(t.subjects) and s.starts_at > now() + interval '24 hours'
     and class_size(s.id) < 3 and can_meet(c.parent_id, t.id) and not tutor_is_full(t.id, s.starts_at)
     and not exists (select 1 from sessions x where x.child_id = c.id and x.status in ('proposed','confirmed','reported','completed')
           and week_of(x.starts_at) = week_of(s.starts_at))
   order by (s.starts_at at time zone 'America/New_York')::date,
     (select count(distinct x.starts_at) from sessions x where x.tutor_id = t.id and x.status in ('confirmed','reported','completed')
        and date_trunc('month', x.starts_at) = date_trunc('month', s.starts_at)), s.starts_at $$;

create function public.join_class(p_slot uuid, p_child uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
declare s availability_slots;
begin
  perform pg_advisory_xact_lock(hashtext(p_slot::text));
  perform pg_advisory_xact_lock(hashtext(p_child::text));
  if not exists (select 1 from open_classes() o where o.slot_id = p_slot and o.child_id = p_child)
  then raise exception 'That class is no longer available'; end if;
  select * into s from availability_slots where id = p_slot;
  insert into sessions (tutor_id, child_id, parent_id, subject, topic, starts_at, ends_at, status, room, slot_id)
  values (s.tutor_id, p_child, auth.uid(), s.subject, s.topic, s.starts_at, s.starts_at + interval '60 minutes', 'confirmed', s.room, s.id);
end $$;

create or replace function public.answer_session(p_id uuid, p_action text) returns void
language plpgsql security definer set search_path to 'public' as $$
declare x sessions;
begin
  select * into x from sessions where id = p_id for update;
  if x.id is null or not coalesce(auth.uid() in (x.parent_id, x.tutor_id) or is_admin(), false) then raise exception 'Not allowed'; end if;
  if p_action <> 'cancel' or x.status not in ('proposed','confirmed') then raise exception 'Not allowed'; end if;
  if x.parent_id = auth.uid() and x.starts_at < now() + interval '24 hours'
  then raise exception 'Classes can only be left up to 24 hours before. Contact Axion instead.'; end if;
  if x.tutor_id = auth.uid() and x.slot_id is not null then perform remove_class(x.slot_id);
  else update sessions set status = 'cancelled', room = null where id = p_id; end if;
end $$;

create or replace function public.report_session(p_id uuid, p_minutes integer) returns void
language plpgsql security definer set search_path to 'public' as $$
declare x sessions;
begin
  select * into x from sessions where id = p_id and tutor_id = auth.uid();
  if x.id is null or x.status <> 'confirmed' or x.starts_at >= now() or p_minutes not between 1 and 120
  then raise exception 'You can only report a class that has started'; end if;
  update sessions set status = 'reported', minutes = p_minutes where tutor_id = x.tutor_id and starts_at = x.starts_at and status = 'confirmed';
end $$;

create or replace function public.admin_approve_hours(p_id uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
declare x sessions;
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  select * into x from sessions where id = p_id;
  update sessions set status = 'completed' where tutor_id = x.tutor_id and starts_at = x.starts_at and status = 'reported';
end $$;

create or replace function public.remove_subject(p_subject text) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if exists (select 1 from availability_slots a where a.tutor_id = auth.uid() and a.subject = p_subject and a.starts_at > now() and class_size(a.id) > 0)
  then raise exception 'Students have joined a class in this subject. Teach or cancel it first.'; end if;
  update tutor_profiles set subjects = array_remove(subjects, p_subject)
   where id = auth.uid() and p_subject = any(subjects) and cardinality(subjects) > 1;
  if not found then raise exception 'You need at least one subject'; end if;
  delete from availability_slots where tutor_id = auth.uid() and subject = p_subject and starts_at > now();
end $$;

create function public.my_classes() returns jsonb language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object('slot_id', a.id, 'starts_at', a.starts_at, 'subject', a.subject, 'topic', a.topic, 'band', a.band,
      'room', case when class_size(a.id) > 0 then a.room end,
      'students', coalesce((select jsonb_agg(short_name(concat_ws(' ', c.nickname, c.last_name)) || ', grade ' || c.grade)
          from sessions x join children c on c.id = x.child_id where x.slot_id = a.id and x.status in ('confirmed','reported','completed')), '[]'::jsonb),
      'session_id', (select x.id from sessions x where x.slot_id = a.id and x.status = 'confirmed' limit 1)) order by a.starts_at), '[]'::jsonb)
    from availability_slots a where a.tutor_id = auth.uid()
     and (a.starts_at > now() - interval '1 day' or exists (select 1 from sessions x where x.slot_id = a.id and x.status = 'confirmed')) $$;

create function public.admin_classes() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  return jsonb_build_object(
    'classes', coalesce((select jsonb_agg(jsonb_build_object('slot_id', a.id, 'starts_at', a.starts_at, 'subject', a.subject, 'topic', a.topic, 'band', a.band,
        'tutor', t.full_name, 'tutor_email', u.email, 'room', a.room,
        'students', coalesce((select jsonb_agg(jsonb_build_object('session_id', x.id, 'child', concat_ws(' ', c.nickname, c.last_name),
              'parent', p.full_name, 'phone', p.phone, 'email', pu.email))
            from sessions x join children c on c.id = x.child_id join profiles p on p.id = x.parent_id join auth.users pu on pu.id = x.parent_id
            where x.slot_id = a.id and x.status = 'confirmed'), '[]'::jsonb)) order by a.starts_at)
      from availability_slots a join profiles t on t.id = a.tutor_id join auth.users u on u.id = a.tutor_id
      where a.topic is not null and a.starts_at > now() - interval '1 day'
        and (a.starts_at > now() + interval '24 hours' or class_size(a.id) > 0)), '[]'::jsonb),
    'hours', coalesce((select jsonb_agg(q) from (select (array_agg(x.id))[1] as session_id, x.starts_at, t.full_name as tutor, max(x.minutes) as minutes, count(*) as students
        from sessions x join profiles t on t.id = x.tutor_id where x.status = 'reported' group by x.tutor_id, x.starts_at, t.full_name order by x.starts_at) q), '[]'::jsonb),
    'waiting', coalesce((select jsonb_agg(jsonb_build_object('child_id', c.id, 'child', concat_ws(' ', c.nickname, c.last_name), 'grade', c.grade,
          'parent', p.full_name, 'phone', p.phone, 'email', u.email, 'consent', public.parent_is_ready(c.parent_id)) order by c.created_at)
        from children c join profiles p on p.id = c.parent_id join auth.users u on u.id = c.parent_id
        where not exists (select 1 from child_approvals k where k.child_id = c.id)), '[]'::jsonb),
    'idle', coalesce((select jsonb_agg(p.full_name order by p.full_name) from tutor_profiles t join profiles p on p.id = t.id
        where t.status = 'approved' and not t.paused and not exists (select 1 from sessions x where x.tutor_id = t.id and x.status in ('confirmed','reported','completed')
          and date_trunc('month', x.starts_at at time zone 'America/New_York') = date_trunc('month', now() at time zone 'America/New_York'))), '[]'::jsonb));
end $$;

create function public.admin_approve_child(p_child uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  insert into child_approvals (child_id) values (p_child) on conflict do nothing;
end $$;

create or replace function public.admin_dashboard() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  return jsonb_build_object(
    'applications', (select count(*) from tutor_profiles t join tutor_applications a on a.tutor_id = t.id where t.status = 'pending'),
    'hours', (select count(distinct (tutor_id, starts_at)) from sessions where status = 'reported'),
    'behind', coalesce((select jsonb_agg(p.full_name order by p.full_name) from tutor_profiles t join profiles p on p.id = t.id
       where t.status = 'approved' and not t.paused and (tutor_commitment(t.id)->>'misses')::int > 0), '[]'::jsonb));
end $$;

create or replace function public.current_consent_version() returns text language sql immutable as $$ select 'v8-2026-12'::text $$;

revoke execute on function public.parent_open_times(), public.request_time(uuid,uuid,text), public.my_requests(), public.cancel_request(uuid),
  public.admin_requests(), public.admin_answer_request(uuid,boolean), public.admin_match_options(), public.admin_propose_session(uuid,uuid,text) from authenticated;
revoke all on function public.class_size(uuid), public.create_class(timestamptz,text,text,text), public.remove_class(uuid), public.open_classes(),
  public.join_class(uuid,uuid), public.my_classes(), public.admin_classes(), public.admin_approve_child(uuid) from public, anon;
revoke execute on function public.class_size(uuid) from authenticated;
grant execute on function public.create_class(timestamptz,text,text,text), public.remove_class(uuid), public.open_classes(),
  public.join_class(uuid,uuid), public.my_classes(), public.admin_classes(), public.admin_approve_child(uuid) to authenticated;

do $$ begin
  execute replace(replace(pg_get_functiondef('public.admin_people()'::regprocedure),
    'select sum(minutes) from sessions s where s.tutor_id = t.id and s.status = ''completed''',
    'select sum(m) from (select max(minutes) m from sessions where tutor_id = t.id and status = ''completed'' group by starts_at) q'),
    'select sum(minutes) from sessions s where s.tutor_id = t.id and s.status = ''reported''',
    'select sum(m) from (select max(minutes) m from sessions where tutor_id = t.id and status = ''reported'' group by starts_at) q');
  execute replace(replace(pg_get_functiondef('public.tutor_commitment(uuid)'::regprocedure),
    'select count(*) from sessions', 'select count(distinct starts_at) from sessions'),
    'from availability_slots', 'from availability_slots');
end $$;
