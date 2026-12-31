alter table public.tutor_profiles drop constraint tutor_profiles_max_per_month_check;
alter table public.tutor_profiles add constraint tutor_profiles_max_per_month_check check (max_per_month between 2 and 6);
