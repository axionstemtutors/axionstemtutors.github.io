-- Hours count as soon as the tutor reports them. Admins filter by date and mark what they have recorded elsewhere.
alter table public.sessions add column recorded_at timestamptz;
update public.sessions set status = 'completed' where status = 'reported';
do $do$
declare d text := pg_get_functiondef('public.report_session(uuid,integer)'::regprocedure); n text;
begin
  n := replace(d, 'set status = ''reported''', 'set status = ''completed''');
  if n = d then raise exception 'report_session not updated'; end if;
  execute n;
end $do$;
revoke execute on function public.admin_approve_hours(uuid) from authenticated;

create function public.admin_hours(p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  return coalesce((
    with c as (select tutor_id, starts_at, max(minutes) as m, bool_and(recorded_at is not null) as rec
                 from sessions where status = 'completed' group by tutor_id, starts_at),
    t as (select c.tutor_id, p.full_name,
        coalesce(sum(m) filter (where (starts_at at time zone 'America/New_York')::date between coalesce(p_from, '-infinity') and coalesce(p_to, 'infinity')), 0) as minutes,
        count(*) filter (where (starts_at at time zone 'America/New_York')::date between coalesce(p_from, '-infinity') and coalesce(p_to, 'infinity')) as classes,
        coalesce(jsonb_agg(jsonb_build_object('starts_at', starts_at, 'minutes', m) order by starts_at) filter (where not rec), '[]'::jsonb) as fresh
      from c join profiles p on p.id = c.tutor_id group by c.tutor_id, p.full_name)
    select jsonb_agg(jsonb_build_object('tutor_id', tutor_id, 'tutor', full_name, 'minutes', minutes, 'classes', classes, 'fresh', fresh) order by full_name) from t
  ), '[]'::jsonb);
end $$;

-- Marks only the classes that were on screen, so a later report is never skipped.
create function public.admin_mark_recorded(p_tutor uuid, p_starts timestamptz[]) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  update sessions set recorded_at = now() where tutor_id = p_tutor and status = 'completed' and recorded_at is null and starts_at = any(p_starts);
end $$;
revoke all on function public.admin_hours(date, date), public.admin_mark_recorded(uuid, timestamptz[]) from public, anon;
grant execute on function public.admin_hours(date, date), public.admin_mark_recorded(uuid, timestamptz[]) to authenticated;

create function public.email_admins(p_key text, p_subject text, p_body text) returns void
language sql security definer set search_path to 'public' as $$
  select queue_email(p_key || '-' || id, id, p_subject, p_body) from profiles where role = 'admin' $$;

create function public.email_admin_events() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  if tg_table_name = 'tutor_applications' then
    perform email_admins('app-' || new.tutor_id, 'New tutor application', 'Read it here: https://axionstemtutors.github.io/admin-tutors.html');
  elsif tg_table_name = 'contact_messages' then
    -- safety concerns already have their own email; the daily cap protects the Gmail sending limit
    if new.topic is distinct from 'Safety concern'
       and (select count(*) from contact_messages where created_at > now() - interval '24 hours') <= 30 then
      perform email_admins('msg-' || new.id, 'New contact message', 'Read it on your dashboard: https://axionstemtutors.github.io/admin-dashboard.html');
    end if;
  elsif old.status = 'confirmed' and new.status = 'cancelled' and auth.uid() = new.tutor_id then
    perform email_admins('tcancel-' || new.tutor_id || '-' || extract(epoch from new.starts_at) || '-' || txid_current(), 'A tutor cancelled a class with students',
      'The ' || new.subject || ' class on ' || eastern_text(new.starts_at) || ' was cancelled by the tutor. The families were emailed.');
  end if;
  return new;
end $$;
revoke all on function public.email_admins(text, text, text), public.email_admin_events() from public, anon, authenticated;
create trigger email_admin_application after insert on public.tutor_applications for each row execute function public.email_admin_events();
create trigger email_admin_message after insert on public.contact_messages for each row execute function public.email_admin_events();
create trigger email_admin_cancel after update of status on public.sessions for each row execute function public.email_admin_events();
