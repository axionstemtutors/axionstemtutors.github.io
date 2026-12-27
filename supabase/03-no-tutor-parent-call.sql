-- Run once in Supabase > SQL Editor.
-- Tutor approval no longer needs a call with the parent. It needs signed consent and a checked reference.
begin;
alter table public.tutor_profiles add column if not exists reference_confirmed_at timestamptz;

create or replace function public.current_tutor_form_version() returns text
language sql immutable as $$ select 'tv2-2026-12'::text $$;

-- p_call_confirmed keeps its old name so the page does not break. It now means "reference checked".
create or replace function public.admin_set_tutor_status(p_tutor uuid, p_status text, p_call_confirmed boolean default false, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Not allowed'; end if;
  if p_status not in ('pending','approved','rejected') then raise exception 'Bad status'; end if;
  if p_status = 'approved' then
    if not coalesce(p_call_confirmed, false) then
      raise exception 'Please confirm that you checked the reference first';
    end if;
    if not exists (select 1 from public.tutor_guardian_consents
                    where tutor_id = p_tutor and form_version = public.current_tutor_form_version()) then
      raise exception 'The guardian has not given consent yet';
    end if;
  end if;
  update public.tutor_profiles
     set status = p_status,
         admin_note = left(p_note, 500),
         approved_at = case when p_status = 'approved' then now() else null end,
         approved_by = case when p_status = 'approved' then auth.uid() else null end,
         reference_confirmed_at = case when p_status = 'approved' then now() else null end
   where id = p_tutor;
end $$;
commit;
