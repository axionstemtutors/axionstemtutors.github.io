-- "Computer Science" capitalisation, Fairfax County aligned topics, and the two-classes-a-month hours rule.
alter table tutor_applications drop constraint tutor_applications_subjects_check;
alter table children drop constraint children_subjects_check;
alter table sessions drop constraint sessions_subject_check;
alter table availability_slots drop constraint availability_slots_subject_check;
alter table tutor_subject_requests drop constraint tutor_subject_requests_subject_check;

update tutor_applications set subjects = array_replace(subjects, 'Computer science', 'Computer Science') where 'Computer science' = any(subjects);
update tutor_applications set answers = (answers - 'Computer science') || jsonb_build_object('Computer Science', answers->'Computer science') where answers ? 'Computer science';
update tutor_profiles set subjects = array_replace(subjects, 'Computer science', 'Computer Science') where 'Computer science' = any(subjects);
update children set subjects = array_replace(subjects, 'Computer science', 'Computer Science') where 'Computer science' = any(subjects);
update sessions set subject = 'Computer Science' where subject = 'Computer science';
update availability_slots set subject = 'Computer Science' where subject = 'Computer science';
update tutor_subject_requests set subject = 'Computer Science' where subject = 'Computer science';
update session_requests set subject = 'Computer Science' where subject = 'Computer science';

alter table tutor_applications add constraint tutor_applications_subjects_check check (cardinality(subjects) between 1 and 3 and subjects <@ array['Math','Science','Computer Science']);
alter table children add constraint children_subjects_check check (cardinality(subjects) between 1 and 3 and subjects <@ array['Math','Science','Computer Science']);
alter table sessions add constraint sessions_subject_check check (subject in ('Math','Science','Computer Science'));
alter table availability_slots add constraint availability_slots_subject_check check (subject in ('Math','Science','Computer Science'));
alter table tutor_subject_requests add constraint tutor_subject_requests_subject_check check (subject in ('Math','Science','Computer Science'));

create or replace function public.class_topics() returns jsonb language sql immutable as $f$ select '{
 "Math":{"2-3":["Addition and subtraction","Place value","Multiplication and division facts","Intro to fractions","Time and money","Shapes and measurement","Homework help and review"],
   "4":["Multiplication and division","Fractions","Decimals","Geometry","Measurement","Homework help and review"],
   "5-6":["Fractions and mixed numbers","Decimals and percents","Ratios and proportions","Order of operations and equations","Integers","Geometry and measurement","Homework help and review"]},
 "Science":{"2-3":["Animals and habitats","Plants and life cycles","Weather and the water cycle","Matter","Forces and simple machines","Soil","Homework help and review"],
   "4":["Plant and animal structures","Virginia ecosystems and resources","Weather","Oceans","Solar system and moon","Homework help and review"],
   "5-6":["Force, motion and energy","Electricity and magnetism","Light and sound","Landforms","Astronomy","Weather and atmosphere","Water and matter","Homework help and review"]},
 "Computer Science":{"2-3":["Scratch basics","Patterns and sequences","Homework help and review"],
   "4":["Scratch loops","Scratch events","Simple games","Homework help and review"],
   "5-6":["Scratch games","Intro to Python","Problem solving","Homework help and review"]}}'::jsonb $f$;

-- Service hours count only for calendar months (Eastern time) with two or more taught classes.
create or replace function public.admin_hours(p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path to 'public' as $f$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  return coalesce((
    with c as (select tutor_id, starts_at, max(minutes) as m, bool_and(recorded_at is not null) as rec,
                      (starts_at at time zone 'America/New_York')::date as d
                 from sessions where status = 'completed' group by tutor_id, starts_at),
    e as (select c.*, date_trunc('month', d)::date as mon,
                 count(*) over (partition by tutor_id, date_trunc('month', d)) as in_month from c),
    mo as (select tutor_id, mon, max(in_month) as classes, sum(m) as minutes from e
            where d between coalesce(p_from, '-infinity') and coalesce(p_to, 'infinity') group by tutor_id, mon),
    t as (select e.tutor_id, p.full_name,
        coalesce(sum(m) filter (where in_month >= 2 and d between coalesce(p_from, '-infinity') and coalesce(p_to, 'infinity')), 0) as minutes,
        coalesce(jsonb_agg(jsonb_build_object('starts_at', starts_at, 'minutes', m) order by starts_at) filter (where not rec and in_month >= 2), '[]'::jsonb) as fresh
      from e join profiles p on p.id = e.tutor_id group by e.tutor_id, p.full_name)
    select jsonb_agg(jsonb_build_object('tutor_id', tutor_id, 'tutor', full_name, 'minutes', minutes, 'fresh', fresh,
        'months', coalesce((select jsonb_agg(jsonb_build_object('month', mon, 'classes', classes, 'minutes', minutes) order by mon) from mo where mo.tutor_id = t.tutor_id), '[]'::jsonb)
      ) order by full_name) from t
  ), '[]'::jsonb);
end $f$;
