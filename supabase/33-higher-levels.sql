-- A child sees classes at their own level, plus higher ones:
-- grade 2: 2-3 and 4. Grade 3: 2-3, 4 and 5-6. Grade 4: 4 and 5-6. Grades 5-6: 5-6.
drop function public.open_classes();
create function public.open_classes()
returns table(slot_id uuid, starts_at timestamptz, subject text, topic text, tutor_name text, child_id uuid, child_name text, seats_left integer, band text, higher boolean)
language sql stable security definer set search_path to 'public' as $$
  select s.id, s.starts_at, s.subject, s.topic, short_name(p.full_name), c.id, c.nickname, 3 - class_size(s.id), s.band,
         s.band <> case when c.grade <= 3 then '2-3' when c.grade = 4 then '4' else '5-6' end
    from availability_slots s
    join tutor_profiles t on t.id = s.tutor_id and not t.paused
    join profiles p on p.id = t.id
    join children c on c.parent_id = auth.uid() and s.subject = any(c.subjects)
         and s.band = any(case when c.grade <= 2 then array['2-3','4']
                               when c.grade = 3 then array['2-3','4','5-6']
                               when c.grade = 4 then array['4','5-6']
                               else array['5-6'] end)
    join child_approvals ok on ok.child_id = c.id
   where s.topic is not null and s.subject = any(t.subjects) and s.starts_at > now() + interval '24 hours'
     and class_size(s.id) < 3 and can_meet(c.parent_id, t.id) and not tutor_is_full(t.id, s.starts_at)
     and not exists (select 1 from sessions x where x.child_id = c.id and x.status in ('proposed','confirmed','reported','completed')
           and week_of(x.starts_at) = week_of(s.starts_at))
   order by (s.starts_at at time zone 'America/New_York')::date,
     (select count(distinct x.starts_at) from sessions x where x.tutor_id = t.id and x.status in ('confirmed','reported','completed')
        and date_trunc('month', x.starts_at) = date_trunc('month', s.starts_at)), s.starts_at
$$;
revoke all on function public.open_classes() from public, anon;
grant execute on function public.open_classes() to authenticated;
