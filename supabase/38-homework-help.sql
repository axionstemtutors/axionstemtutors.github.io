-- "Homework help and review" topic. Parents add a short note, seen only by that tutor and admins.
alter table public.sessions add column homework_note text check (char_length(homework_note) <= 200);

do $do$
declare d text; n text;
begin
  d := pg_get_functiondef('public.class_topics()'::regprocedure);
  n := replace(d, '"]', '","Homework help and review"]');
  if n = d then raise exception 'topics not updated'; end if;
  execute n;

  d := pg_get_functiondef('public.join_class(uuid,uuid)'::regprocedure);
  n := replace(d, 'p_child uuid)', 'p_child uuid, p_note text DEFAULT NULL)');
  n := replace(n, 'insert into sessions (', 'if s.topic = ''Homework help and review'' and length(btrim(coalesce(p_note, ''''))) < 5
  then raise exception ''Tell us briefly what homework your child needs help with''; end if;
  insert into sessions (homework_note, ');
  n := replace(n, 'values (s.tutor_id,', 'values (case when s.topic = ''Homework help and review'' then left(btrim(p_note), 200) end, s.tutor_id,');
  if position('p_note text' in n) = 0 or position('(homework_note, ' in n) = 0 or position('left(btrim(p_note)' in n) = 0 then raise exception 'join_class not updated'; end if;
  drop function public.join_class(uuid, uuid);
  execute n;

  d := pg_get_functiondef('public.my_classes()'::regprocedure);
  n := replace(d, '|| '', grade '' || c.grade)', '|| '', grade '' || c.grade || coalesce('' - needs help with: '' || x.homework_note, ''''))');
  if n = d then raise exception 'my_classes not updated'; end if;
  execute n;

  d := pg_get_functiondef('public.admin_classes()'::regprocedure);
  n := replace(d, '''session_id'', x.id,', '''session_id'', x.id, ''note'', x.homework_note,');
  if n = d then raise exception 'admin_classes not updated'; end if;
  execute n;
end $do$;
revoke all on function public.join_class(uuid, uuid, text) from public, anon;
grant execute on function public.join_class(uuid, uuid, text) to authenticated;
