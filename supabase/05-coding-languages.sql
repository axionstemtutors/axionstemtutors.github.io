-- Run once, after 04-tutor-application.sql.
begin;
alter table public.tutor_applications
  add column languages text[] not null default '{}'
    check (languages <@ array['Scratch','Python','Java','JavaScript']),
  add column other_languages text not null default '' check (char_length(other_languages) <= 100);
grant insert (languages, other_languages) on public.tutor_applications to authenticated;
grant update (languages, other_languages) on public.tutor_applications to authenticated;
commit;
