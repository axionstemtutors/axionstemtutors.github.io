-- Event emails are queued here and sent by a Google Apps Script on the Axion Gmail.
create table public.email_outbox (id bigint generated always as identity primary key, key text not null unique,
  to_email text not null, subject text not null, body text not null, created_at timestamptz not null default now(), sent_at timestamptz);
create table public.email_sender (only_row boolean primary key default true check (only_row), secret_hash text not null);
alter table public.email_outbox enable row level security;
alter table public.email_sender enable row level security;
revoke all on public.email_outbox, public.email_sender from anon, authenticated;

create function public.queue_email(p_key text, p_user uuid, p_subject text, p_body text) returns void
language sql security definer set search_path to 'public' as $$
  insert into email_outbox (key, to_email, subject, body)
  select p_key, u.email, p_subject, 'Hello,' || chr(10) || chr(10) || p_body || chr(10) || chr(10)
      || 'See your classes: https://axionstemtutors.github.io/sessions.html' || chr(10) || chr(10) || 'Axion STEM Tutors'
    from auth.users u where u.id = p_user and u.email is not null
  on conflict (key) do nothing $$;

create function public.eastern_text(t timestamptz) returns text language sql stable as $$
  select to_char(t at time zone 'America/New_York', 'Dy, Mon FMDD "at" FMHH12:MI AM') || ' Eastern' $$;

create function public.email_on_session() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare kid text; w text := eastern_text(new.starts_at); what text := new.subject || coalesce(': ' || new.topic, '');
begin
  select short_name(concat_ws(' ', nickname, last_name)) into kid from children where id = new.child_id;
  kid := coalesce(kid, 'A student');
  if tg_op = 'INSERT' and new.status = 'confirmed' then
    perform queue_email('join-p-' || new.id, new.parent_id, 'Class signup: ' || w, kid || ' is signed up for ' || what || ' on ' || w || '. The video link is on your classes page.');
    perform queue_email('join-t-' || new.id, new.tutor_id, 'A student joined your class: ' || w, kid || ' joined your ' || what || ' class on ' || w || '.');
  elsif tg_op = 'UPDATE' and old.status = 'confirmed' and new.status = 'cancelled' then
    perform queue_email('cancel-p-' || new.id, new.parent_id, 'Class cancelled: ' || w, kid || ' is no longer in the ' || what || ' class on ' || w || '. The class was cancelled or your child was removed.');
    perform queue_email('cancel-t-' || new.tutor_id || '-' || extract(epoch from new.starts_at) || '-' || txid_current(), new.tutor_id, 'Class change: ' || w, 'Your ' || what || ' class on ' || w || ' changed: it was cancelled or a student left. Check your classes page.');
  end if;
  return new;
end $$;
create trigger email_on_session after insert or update of status on public.sessions for each row execute function public.email_on_session();

create function public.email_on_safety() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare a record;
begin
  if new.topic = 'Safety concern' then
    for a in select id from profiles where role = 'admin' loop
      perform queue_email('safety-' || new.id || '-' || a.id, a.id, 'Safety concern received', 'A safety concern was sent through the contact page. Read it on your dashboard: https://axionstemtutors.github.io/admin-dashboard.html');
    end loop;
  end if;
  return new;
end $$;
create trigger email_on_safety after insert on public.contact_messages for each row execute function public.email_on_safety();

create function public.check_sender(p_secret text) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not exists (select 1 from email_sender where secret_hash = encode(sha256(convert_to(coalesce(p_secret, ''), 'UTF8')), 'hex'))
  then raise exception 'Not allowed'; end if;
end $$;

create function public.email_batch(p_secret text) returns table (id bigint, to_email text, subject text, body text)
language plpgsql security definer set search_path to 'public' as $$
#variable_conflict use_column
declare x record; w text;
begin
  perform check_sender(p_secret);
  for x in select * from sessions where status = 'confirmed' and slot_id is not null and starts_at > now() and starts_at <= now() + interval '24 hours' loop
    w := eastern_text(x.starts_at);
    perform queue_email('rem-p-' || x.id, x.parent_id, 'Reminder: class ' || w, 'Your child has a ' || x.subject || ' class on ' || w || '. The video link is on your classes page.');
    perform queue_email('rem-t-' || x.tutor_id || '-' || extract(epoch from x.starts_at), x.tutor_id, 'Reminder: you teach ' || w, 'You have a ' || x.subject || ' class on ' || w || '. Keep your camera on.');
  end loop;
  return query select o.id, o.to_email, o.subject, o.body from email_outbox o
    where o.sent_at is null and o.created_at > now() - interval '2 days' order by o.id limit 20;
end $$;

create function public.email_sent(p_secret text, p_ids bigint[]) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  perform check_sender(p_secret);
  update email_outbox set sent_at = now() where id = any(p_ids);
end $$;

revoke all on function public.queue_email(text,uuid,text,text), public.check_sender(text), public.email_on_session(), public.email_on_safety(),
  public.email_batch(text), public.email_sent(text,bigint[]) from public, anon, authenticated;
grant execute on function public.email_batch(text), public.email_sent(text,bigint[]) to anon;
