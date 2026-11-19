-- HeyKiki accounts, step 1: one profile row per signed-in user.
-- Run this once in Supabase: Dashboard > SQL Editor > New query > paste > Run.
-- Safe to run twice.

create table if not exists public.profiles (
  id            uuid primary key references auth.users (id) on delete cascade,
  email         text,
  full_name     text,
  avatar_url    text,
  plan          text not null default 'free' check (plan in ('free', 'pro')),
  marketing_ok  boolean not null default false,
  created_at    timestamptz not null default now(),
  last_seen_at  timestamptz not null default now()
);

-- Row Level Security: nobody can touch the table through the public API except to read their OWN row.
-- (The website server uses the secret key for anything else, e.g. marking a user as pro after payment.)
alter table public.profiles enable row level security;

drop policy if exists "read own profile" on public.profiles;
create policy "read own profile" on public.profiles
  for select to authenticated
  using ((select auth.uid()) = id);

-- Only the signed-in role may read; no direct writes from browsers.
revoke all on public.profiles from anon, authenticated;
grant select on public.profiles to authenticated;

-- Create the profile automatically when someone signs in for the first time.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
begin
  insert into public.profiles (id, email, full_name, avatar_url)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name'),
    new.raw_user_meta_data ->> 'avatar_url'
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Handy counts for you (run in the SQL editor any time):
--   select count(*) as users from public.profiles;
--   select plan, count(*) from public.profiles group by plan;
--   select email, plan, created_at from public.profiles order by created_at desc limit 50;
