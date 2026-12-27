-- Run once, after 07. Private storage for session audio.
begin;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('recordings', 'recordings', false, 10485760, array['audio/webm']);

alter table public.sessions add column keep_recording boolean not null default false;
-- The daily cleanup needs to read which recordings to keep.
grant select (id, keep_recording) on public.sessions to service_role;

-- Only the session's tutor, around the session time, while consent and approval still stand.
create or replace function public.can_record(p_session text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from sessions s
    where s.id::text = p_session and s.tutor_id = auth.uid() and s.status = 'confirmed'
      and now() between s.starts_at - interval '15 minutes' and s.ends_at + interval '30 minutes'
      and can_meet(s.parent_id, s.tutor_id))
$$;

create or replace function public.admin_recording_sessions()
returns table (id uuid, starts_at timestamptz, subject text, status text, tutor_name text, nickname text, keep boolean)
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  return query
    select s.id, s.starts_at, s.subject, s.status, p.full_name, c.nickname, s.keep_recording
      from sessions s join profiles p on p.id = s.tutor_id left join children c on c.id = s.child_id
     where s.starts_at < now() + interval '15 minutes' and s.status in ('confirmed','reported','completed','cancelled')
     order by s.starts_at desc;
end $$;

-- "Keep" stops automatic deletion while a safety or legal matter is open.
create or replace function public.admin_keep_recording(p_id uuid, p_keep boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  update sessions set keep_recording = p_keep where id = p_id;
end $$;

revoke execute on function public.can_record(text), public.admin_recording_sessions(), public.admin_keep_recording(uuid,boolean) from public, anon;
grant execute on function public.can_record(text), public.admin_recording_sessions(), public.admin_keep_recording(uuid,boolean) to authenticated;

create policy "recording upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'recordings' and public.can_record((storage.foldername(name))[1]));
create policy "recording admin read" on storage.objects for select to authenticated
  using (bucket_id = 'recordings' and public.is_admin());
create policy "recording admin delete" on storage.objects for delete to authenticated
  using (bucket_id = 'recordings' and public.is_admin());

create or replace function public.current_consent_version() returns text
language sql immutable as $$ select 'v3-2026-12'::text $$;
create or replace function public.current_tutor_form_version() returns text
language sql immutable as $$ select 'tv5-2026-12'::text $$;
commit;
