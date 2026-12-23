-- FX World — Supabase setup (educational simulation, fictional demo, no real money)
-- Paste this whole file into Supabase → SQL Editor → Run, once.
-- Covers all three scopes: accounts, demo trades/balances, admin data.
-- Nothing here takes real deposits or places real trades.

-- 1) Profiles (one per signed-up user)
create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  email text,
  display_name text,
  created_at timestamptz not null default now()
);

-- 2) Admins (only added by hand in Supabase table editor / service role;
--    users can never make themselves admin from the website)
create table if not exists public.admin_users (
  user_id uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

create or replace function public.is_admin()
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (select 1 from public.admin_users where user_id = auth.uid());
$$;

-- 3) Demo account (fictional balance, resets are an admin/owner action)
create table if not exists public.demo_accounts (
  user_id uuid primary key references auth.users (id) on delete cascade,
  balance numeric(14,2) not null default 10000.00 check (balance >= 0),
  currency text not null default 'USD (demo)',
  updated_at timestamptz not null default now()
);

-- 4) Demo trades (simulated prices only)
create table if not exists public.demo_trades (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  symbol text not null check (symbol in ('BTC/USD','ETH/USD','SOL/USD','XAU/USD','EUR/USD','NAS100')),
  side text not null check (side in ('buy','sell')),
  amount numeric(14,2) not null check (amount > 0),
  entry_price numeric(18,6) not null check (entry_price > 0),
  exit_price numeric(18,6) check (exit_price is null or exit_price > 0),
  pnl numeric(14,2),
  status text not null default 'open' check (status in ('open','closed')),
  opened_at timestamptz not null default now(),
  closed_at timestamptz
);

-- 5) Site settings (the admin panel text boxes, e.g. hero numbers)
create table if not exists public.site_settings (
  key text primary key,
  value text not null,
  updated_at timestamptz not null default now()
);

insert into public.site_settings (key, value) values
  ('simulation_banner', 'Educational simulation — fictional demo, no real money'),
  ('traders_claim', '2.4M'),
  ('signal_claim', '98%'),
  ('support_claim', '24/7')
on conflict (key) do nothing;

-- 6) New signup → profile + demo account automatically
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, email) values (new.id, new.email)
    on conflict (id) do nothing;
  insert into public.demo_accounts (user_id) values (new.id)
    on conflict (user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- 7) Row security: each user sees only his own demo account and trades.
--    Admins can read all (for the admin panel) but the public site
--    can only read site_settings.
alter table public.profiles enable row level security;
alter table public.admin_users enable row level security;
alter table public.demo_accounts enable row level security;
alter table public.demo_trades enable row level security;
alter table public.site_settings enable row level security;

drop policy if exists "own profile read" on public.profiles;
create policy "own profile read" on public.profiles
  for select using (auth.uid() = id or public.is_admin());

drop policy if exists "own profile update" on public.profiles;
create policy "own profile update" on public.profiles
  for update using (auth.uid() = id) with check (auth.uid() = id);

drop policy if exists "admin list admin only" on public.admin_users;
create policy "admin list admin only" on public.admin_users
  for select using (public.is_admin());

drop policy if exists "own demo account read" on public.demo_accounts;
create policy "own demo account read" on public.demo_accounts
  for select using (auth.uid() = user_id or public.is_admin());

drop policy if exists "own demo account update" on public.demo_accounts;
create policy "own demo account update" on public.demo_accounts
  for update using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "own demo trades read" on public.demo_trades;
create policy "own demo trades read" on public.demo_trades
  for select using (auth.uid() = user_id or public.is_admin());

drop policy if exists "own demo trades insert" on public.demo_trades;
create policy "own demo trades insert" on public.demo_trades
  for insert with check (auth.uid() = user_id);

drop policy if exists "own demo trades update" on public.demo_trades;
create policy "own demo trades update" on public.demo_trades
  for update using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "site settings public read" on public.site_settings;
create policy "site settings public read" on public.site_settings
  for select using (true);

drop policy if exists "site settings admin write" on public.site_settings;
create policy "site settings admin write" on public.site_settings
  for all using (public.is_admin()) with check (public.is_admin());

-- 8) Client fallback inserts (if SQL was run after a user already signed up,
--    the website can create that user's own profile/demo row; nobody else's)
drop policy if exists "own profile insert" on public.profiles;
create policy "own profile insert" on public.profiles
  for insert with check (auth.uid() = id);
drop policy if exists "own demo account insert" on public.demo_accounts;
create policy "own demo account insert" on public.demo_accounts
  for insert with check (auth.uid() = user_id);
