-- Sistah-Friends site backend v2 (mirrors the old Google Sheet tabs)
-- Run in the Supabase SQL Editor. Safe to re-run: it recreates the six empty tables.
-- Every table has an "extra" JSON column that keeps the complete form submission.

drop table if exists public.sf_members, public.sf_referrals, public.sf_rsvps,
  public.sf_suggestions, public.sf_other_submissions, public.sf_spotlight cascade;

create table public.sf_members (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  submission_type text,
  first_name text, last_name text, email text, phone text,
  city text, state text, zip text,
  birthday_month text, birthday_day text,
  interests text, how_heard text, referred_by text, notes text,
  extra jsonb not null default '{}'::jsonb
);

create table public.sf_referrals (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  referrer_name text, referrer_email text,
  friend_first_name text, friend_last_name text, friend_email text, friend_phone text,
  note text, consent text,
  extra jsonb not null default '{}'::jsonb
);

create table public.sf_rsvps (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  event_name text, name text, email text, phone text,
  guest_count text, guest_names text, donation text, notes text,
  extra jsonb not null default '{}'::jsonb
);

create table public.sf_suggestions (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  name text, email text, suggestion_type text, suggestion_name text, details text,
  extra jsonb not null default '{}'::jsonb
);

create table public.sf_other_submissions (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  form_name text,
  extra jsonb not null default '{}'::jsonb
);

create table public.sf_spotlight (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  member_name text, name text, url text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  extra jsonb not null default '{}'::jsonb
);

-- Row Level Security: visitors can only ADD rows. Nobody can read them from the website.
alter table public.sf_members enable row level security;
alter table public.sf_referrals enable row level security;
alter table public.sf_rsvps enable row level security;
alter table public.sf_suggestions enable row level security;
alter table public.sf_other_submissions enable row level security;
alter table public.sf_spotlight enable row level security;

create policy "public insert" on public.sf_members for insert to anon, authenticated with check (true);
create policy "public insert" on public.sf_referrals for insert to anon, authenticated with check (true);
create policy "public insert" on public.sf_rsvps for insert to anon, authenticated with check (true);
create policy "public insert" on public.sf_suggestions for insert to anon, authenticated with check (true);
create policy "public insert" on public.sf_other_submissions for insert to anon, authenticated with check (true);

-- Spotlight: submissions must start as pending; only approved rows are publicly readable.
create policy "public insert pending" on public.sf_spotlight for insert to anon, authenticated with check (status = 'pending');
create policy "read approved" on public.sf_spotlight for select to anon, authenticated using (status = 'approved');

-- To approve a Spotlight listing: Table Editor > sf_spotlight > change status to "approved".
-- Sistah-Friends add-on: events calendar + merch orders. Run AFTER the v2 SQL. Safe to re-run.

create table if not exists public.sf_events (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  title text, category text, host text,
  event_date date, start_time text, end_time text,
  venue text, address text, cost text, link text, flyer text, description text,
  official boolean not null default false,
  submitter_name text, submitter_email text, submitter_phone text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  extra jsonb not null default '{}'::jsonb
);

create table if not exists public.sf_orders (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  name text, email text, phone text,
  fulfillment text, shipping_address text, notes text,
  order_summary text, order_total text,
  status text not null default 'new',
  extra jsonb not null default '{}'::jsonb
);

alter table public.sf_events enable row level security;
alter table public.sf_orders enable row level security;

drop policy if exists "public insert pending" on public.sf_events;
drop policy if exists "read approved" on public.sf_events;
drop policy if exists "public insert" on public.sf_orders;

create policy "public insert pending" on public.sf_events for insert to anon, authenticated
  with check (status = 'pending' and official = false);
create policy "read approved" on public.sf_events for select to anon, authenticated
  using (status = 'approved');
create policy "public insert" on public.sf_orders for insert to anon, authenticated with check (true);

-- To publish an event: Table Editor > sf_events > set status to "approved".
-- To add an official gathering yourself: insert a row with official = true, status = approved.
-- Sistah-Friends announcements (powers the bell icon). Safe to re-run.
create table if not exists public.sf_announcements (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  title text not null,
  body text,
  link text,
  published boolean not null default true
);
alter table public.sf_announcements enable row level security;
drop policy if exists "read published" on public.sf_announcements;
create policy "read published" on public.sf_announcements for select to anon, authenticated using (published = true);

insert into public.sf_announcements (title, body, link) values
  ('Welcome to Sistah-Friends', 'Come as a friend. Leave as a sistah. Check the calendar for our next gathering.', '#calendar');

-- To post an announcement: Table Editor > sf_announcements > Insert row (title, body, optional link).
-- To hide one: set published to false.
