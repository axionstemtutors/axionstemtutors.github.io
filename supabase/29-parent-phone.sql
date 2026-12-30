-- Parent phone number (for the WhatsApp group), stored as 571-623-7842. Run after 28.
alter table public.profiles add column phone text check (phone ~ '^[0-9]{3}-[0-9]{3}-[0-9]{4}$');

create function public.my_phone(p_new text default null) returns text
language plpgsql security definer set search_path to 'public' as $$
declare v text;
begin
  if p_new is not null then update profiles set phone = p_new where id = auth.uid() and role = 'parent'; end if;
  select phone into v from profiles where id = auth.uid();
  return v;
end $$;
revoke all on function public.my_phone(text) from public, anon;
grant execute on function public.my_phone(text) to authenticated;

do $$ begin
  execute replace(replace(pg_get_functiondef('public.handle_new_user()'::regprocedure),
    'insert into public.profiles (id, role, full_name)', 'insert into public.profiles (id, role, full_name, phone)'),
    '''''), 100));', '''''), 100),
    case when r = ''parent'' then substring(new.raw_user_meta_data->>''phone'' from ''^[0-9]{3}-[0-9]{3}-[0-9]{4}$'') end);');
  execute replace(pg_get_functiondef('public.admin_people()'::regprocedure),
    '''consent'', (select count(*)', '''phone'', p.phone, ''consent'', (select count(*)');
end $$;
