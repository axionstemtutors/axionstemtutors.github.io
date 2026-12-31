-- Tutors are not emailed each time a student joins or leaves. 24 hours ahead they get one email:
-- the reminder if students are signed up, or a notice that nobody joined.
do $do$
declare d text := pg_get_functiondef('public.email_on_session()'::regprocedure); n text; b text; m text;
begin
  n := regexp_replace(d, '\n\s*perform queue_email\(''join-t-''[^\n]*', '');
  -- Keep the tutor email only when someone else (an admin) makes the change.
  n := regexp_replace(n, '\n(\s*)(perform queue_email\(''cancel-t-''[^\n]*)',
    E'\n\\1if auth.uid() is distinct from new.parent_id and auth.uid() is distinct from new.tutor_id then \\2 end if;');
  if n ~ 'join-t-' or n !~ 'is distinct from new.tutor_id' then raise exception 'email_on_session not updated'; end if;
  execute n;

  b := pg_get_functiondef('public.email_batch(text)'::regprocedure);
  m := replace(b, 'return query select', 'for x in select * from availability_slots a where a.topic is not null and a.starts_at > now()
      and a.starts_at <= now() + interval ''24 hours'' and class_size(a.id) = 0 loop
    w := eastern_text(x.starts_at);
    perform queue_email(''none-'' || x.id, x.tutor_id, ''No students: '' || w, ''Nobody joined your '' || x.subject || '' class on '' || w || '', so it is cancelled. You do not need to attend.'');
  end loop;
  return query select');
  if m = b then raise exception 'email_batch not updated'; end if;
  execute m;
end $do$;
