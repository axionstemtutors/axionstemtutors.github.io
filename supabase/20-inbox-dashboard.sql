-- Contact messages saved here (replaces FormSubmit), plus an admin dashboard summary.
create table public.contact_messages (
  id bigint generated always as identity primary key,
  name text not null check (char_length(btrim(name)) between 1 and 100),
  email text not null check (char_length(email) <= 200 and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  topic text not null check (topic in ('General question','Parent question','Tutor question','Privacy request','Safety concern')),
  message text not null check (char_length(btrim(message)) between 1 and 2000),
  handled boolean not null default false,
  created_at timestamptz not null default now());
alter table public.contact_messages enable row level security;
revoke all on public.contact_messages from anon, authenticated;
grant insert (name, email, topic, message) on public.contact_messages to anon, authenticated;
grant select, delete, update (handled) on public.contact_messages to authenticated;
create policy "anyone sends" on public.contact_messages for insert to anon, authenticated with check (true);
create policy "admin reads" on public.contact_messages for select to authenticated using (public.is_admin());
create policy "admin marks" on public.contact_messages for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "admin deletes" on public.contact_messages for delete to authenticated using (public.is_admin());

-- Simple flood protection: 5 per email and 40 in total per hour.
create function public.limit_contact_messages() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  if (select count(*) from contact_messages where created_at > now() - interval '1 hour' and lower(email) = lower(new.email)) >= 5
     or (select count(*) from contact_messages where created_at > now() - interval '1 hour') >= 40
  then raise exception 'Too many messages'; end if;
  return new;
end $$;
revoke all on function public.limit_contact_messages() from public, anon, authenticated;
create trigger limit_contact_messages before insert on public.contact_messages
  for each row execute function public.limit_contact_messages();

create function public.admin_dashboard() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  return jsonb_build_object(
    'applications', (select count(*) from tutor_profiles t join tutor_applications a on a.tutor_id = t.id where t.status = 'pending'),
    'hours', (select count(*) from sessions where status = 'reported'),
    'unanswered', (select count(*) from sessions where status = 'proposed' and starts_at > now()),
    'behind', coalesce((select jsonb_agg(p.full_name order by p.full_name) from tutor_profiles t join profiles p on p.id = t.id
       where t.status = 'approved' and not t.paused and (tutor_commitment(t.id)->>'misses')::int > 0), '[]'::jsonb));
end $$;
revoke all on function public.admin_dashboard() from public, anon;
grant execute on function public.admin_dashboard() to authenticated;
