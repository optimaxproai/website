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
-- Sistah-Friends v4: member login dashboard + admin console. Run AFTER v2, add-on and bell SQL. Safe to re-run.

-- ADMINS ------------------------------------------------------------
create table if not exists public.sf_admins (email text primary key);
alter table public.sf_admins enable row level security;  -- no policies: only the function below reads it
insert into public.sf_admins (email) values ('designerdestinationsandevents@gmail.com') on conflict do nothing;

create or replace function public.sf_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.sf_admins where lower(email) = lower(coalesce(auth.jwt() ->> 'email','')))
$$;
revoke execute on function public.sf_is_admin() from public, anon;
grant execute on function public.sf_is_admin() to authenticated;

-- MEMBER PROFILES ---------------------------------------------------
create table if not exists public.sf_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text, first_name text, last_name text, phone text, city text, state text,
  birthday_month text, birthday_day text,
  interests text[] not null default '{}',
  offer text, looking_for text, business text, photo_url text,
  notify_email boolean not null default true,
  notify_text boolean not null default false,
  referral_code text unique default substr(md5(random()::text || clock_timestamp()::text), 1, 8),
  notifications_seen_at timestamptz not null default 'epoch',
  created_at timestamptz not null default now()
);
alter table public.sf_profiles enable row level security;
drop policy if exists "own profile read" on public.sf_profiles;
drop policy if exists "own profile update" on public.sf_profiles;
drop policy if exists "admin all" on public.sf_profiles;
create policy "own profile read" on public.sf_profiles for select to authenticated using (id = auth.uid());
create policy "own profile update" on public.sf_profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());
create policy "admin all" on public.sf_profiles for all to authenticated using (public.sf_is_admin()) with check (public.sf_is_admin());

-- First login: create the profile and pre-fill it from the person's earlier signup form.
create or replace function public.sf_claim_profile() returns public.sf_profiles
language plpgsql security definer set search_path = public as $$
declare p public.sf_profiles; m public.sf_members; em text := lower(coalesce(auth.jwt() ->> 'email',''));
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  select * into p from public.sf_profiles where id = auth.uid();
  if found then return p; end if;
  select * into m from public.sf_members
    where lower(email) = em and coalesce(submission_type,'') <> 'Refer a Friend'
    order by created_at desc limit 1;
  insert into public.sf_profiles (id, email, first_name, last_name, phone, city, state, birthday_month, birthday_day, interests)
  values (auth.uid(), em, m.first_name, m.last_name, m.phone, m.city, m.state, m.birthday_month, m.birthday_day,
          coalesce(string_to_array(nullif(m.interests,''), ', '), '{}'))
  returning * into p;
  return p;
end $$;
revoke execute on function public.sf_claim_profile() from public, anon;
grant execute on function public.sf_claim_profile() to authenticated;

create or replace function public.sf_my_referral_count() returns int
language sql stable security definer set search_path = public as $$
  select (select count(*) from public.sf_members m, public.sf_profiles p
            where p.id = auth.uid() and m.referred_by is not null and lower(m.referred_by) = lower(p.referral_code))::int
       + (select count(*) from public.sf_referrals r
            where lower(r.referrer_email) = lower(coalesce(auth.jwt() ->> 'email','')))::int
$$;
revoke execute on function public.sf_my_referral_count() from public, anon;
grant execute on function public.sf_my_referral_count() to authenticated;

-- EXTRA COLUMNS -----------------------------------------------------
alter table public.sf_rsvps add column if not exists attended boolean not null default false;
alter table public.sf_rsvps add column if not exists user_id uuid;
alter table public.sf_events add column if not exists featured boolean not null default false;
alter table public.sf_spotlight add column if not exists kind text not null default 'business';
alter table public.sf_spotlight add column if not exists blurb text;
alter table public.sf_spotlight add column if not exists image_url text;
alter table public.sf_spotlight add column if not exists featured boolean not null default false;
alter table public.sf_announcements add column if not exists audience text not null default 'all';
alter table public.sf_announcements add column if not exists pinned boolean not null default false;

-- SHOP --------------------------------------------------------------
create table if not exists public.sf_shop_items (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  name text not null, kind text not null default 'tee' check (kind in ('tee','hoodie','tote')),
  price numeric(8,2) not null default 0, blurb text,
  colors jsonb not null default '[]'::jsonb, sizes jsonb not null default '[]'::jsonb,
  active boolean not null default true, sort int not null default 0
);
alter table public.sf_shop_items enable row level security;
drop policy if exists "read active" on public.sf_shop_items;
create policy "read active" on public.sf_shop_items for select to anon, authenticated using (active = true);
insert into public.sf_shop_items (name, kind, price, blurb, colors, sizes, sort)
select * from (values
  ('Sistah-Friends Tee','tee',30,'Soft, everyday crew-neck with the full-color Sistah-Friends logo.',
    '[["Black","#1d1520"],["White","#ffffff"],["Royal Purple","#5a1a8c"]]'::jsonb,'["S","M","L","XL","2XL","3XL"]'::jsonb,1),
  ('Sistah-Friends Hoodie','hoodie',55,'Cozy pullover hoodie for cool Atlanta nights and travel days.',
    '[["Black","#1d1520"],["Royal Purple","#5a1a8c"],["Heather Gray","#b9b4bd"]]'::jsonb,'["S","M","L","XL","2XL","3XL"]'::jsonb,2),
  ('Sistah-Friends Tote','tote',25,'Sturdy canvas tote for books, brunch leftovers and giveaway goodies.',
    '[["Natural","#efe4cf"],["Black","#1d1520"]]'::jsonb,'["One Size"]'::jsonb,3)
) v(name,kind,price,blurb,colors,sizes,sort)
where not exists (select 1 from public.sf_shop_items);

-- MEMBERS CAN SEE THEIR OWN SUBMISSIONS -----------------------------
drop policy if exists "own rsvps" on public.sf_rsvps;
create policy "own rsvps" on public.sf_rsvps for select to authenticated using (lower(email) = lower(coalesce(auth.jwt() ->> 'email','')));
drop policy if exists "own orders" on public.sf_orders;
create policy "own orders" on public.sf_orders for select to authenticated using (lower(email) = lower(coalesce(auth.jwt() ->> 'email','')));
drop policy if exists "own events" on public.sf_events;
create policy "own events" on public.sf_events for select to authenticated using (lower(submitter_email) = lower(coalesce(auth.jwt() ->> 'email','')));

-- ADMIN CAN DO EVERYTHING -------------------------------------------
do $$ declare t text; begin
  foreach t in array array['sf_members','sf_referrals','sf_rsvps','sf_suggestions','sf_other_submissions',
                           'sf_spotlight','sf_events','sf_orders','sf_announcements','sf_shop_items']
  loop
    execute format('drop policy if exists "admin all" on public.%I', t);
    execute format('create policy "admin all" on public.%I for all to authenticated using (public.sf_is_admin()) with check (public.sf_is_admin())', t);
  end loop;
end $$;

-- PROFILE PHOTOS ----------------------------------------------------
insert into storage.buckets (id, name, public) values ('avatars','avatars', true) on conflict (id) do nothing;
drop policy if exists "avatars public read" on storage.objects;
drop policy if exists "avatars own write" on storage.objects;
drop policy if exists "avatars own update" on storage.objects;
drop policy if exists "avatars own delete" on storage.objects;
create policy "avatars public read" on storage.objects for select to anon, authenticated using (bucket_id = 'avatars');
create policy "avatars own write" on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "avatars own update" on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "avatars own delete" on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

-- Admin can manage the admin list
drop policy if exists "admin all" on public.sf_admins;
create policy "admin all" on public.sf_admins for all to authenticated using (public.sf_is_admin()) with check (public.sf_is_admin());
-- Shop photos: lets you upload your own merchandise photos from the admin page. Safe to re-run.
alter table public.sf_shop_items add column if not exists image_url text;

insert into storage.buckets (id, name, public) values ('shop','shop', true) on conflict (id) do nothing;
drop policy if exists "shop public read" on storage.objects;
drop policy if exists "shop admin insert" on storage.objects;
drop policy if exists "shop admin update" on storage.objects;
drop policy if exists "shop admin delete" on storage.objects;
create policy "shop public read" on storage.objects for select to anon, authenticated using (bucket_id = 'shop');
create policy "shop admin insert" on storage.objects for insert to authenticated with check (bucket_id = 'shop' and public.sf_is_admin());
create policy "shop admin update" on storage.objects for update to authenticated using (bucket_id = 'shop' and public.sf_is_admin());
create policy "shop admin delete" on storage.objects for delete to authenticated using (bucket_id = 'shop' and public.sf_is_admin());


-- ===== v6: Circle boards =====
-- Sistah-Friends Circle boards + moderation. Run in the zdgybkbbwrvelarijeye project. Safe to re-run.

create table if not exists public.sf_posts (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  circle text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  author_name text,
  author_photo text,
  body text not null check (char_length(body) between 1 and 2000),
  parent_id uuid references public.sf_posts(id) on delete cascade,
  hidden boolean not null default false
);
create index if not exists sf_posts_circle_idx on public.sf_posts (circle, created_at desc);

create table if not exists public.sf_reports (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  post_id uuid not null references public.sf_posts(id) on delete cascade,
  reporter uuid not null references auth.users(id) on delete cascade,
  reason text,
  resolved boolean not null default false
);

alter table public.sf_posts enable row level security;
alter table public.sf_reports enable row level security;

create or replace function public.sf_in_circle(c text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.sf_profiles where id = auth.uid() and c = any(interests))
$$;
revoke execute on function public.sf_in_circle(text) from public, anon;
grant execute on function public.sf_in_circle(text) to authenticated;

drop policy if exists "circle read" on public.sf_posts;
drop policy if exists "circle post" on public.sf_posts;
drop policy if exists "own delete" on public.sf_posts;
drop policy if exists "admin all" on public.sf_posts;
create policy "circle read" on public.sf_posts for select to authenticated using (hidden = false and public.sf_in_circle(circle));
create policy "circle post" on public.sf_posts for insert to authenticated
  with check (user_id = auth.uid() and hidden = false and public.sf_in_circle(circle));
create policy "own delete" on public.sf_posts for delete to authenticated using (user_id = auth.uid());
create policy "admin all" on public.sf_posts for all to authenticated using (public.sf_is_admin()) with check (public.sf_is_admin());

drop policy if exists "report insert" on public.sf_reports;
drop policy if exists "admin all" on public.sf_reports;
create policy "report insert" on public.sf_reports for insert to authenticated with check (reporter = auth.uid());
create policy "admin all" on public.sf_reports for all to authenticated using (public.sf_is_admin()) with check (public.sf_is_admin());


-- ===== v7: Circle live chat =====
-- Sistah-Friends Circle live chat. Run in the zdgybkbbwrvelarijeye project AFTER the Circle boards SQL. Safe to re-run.

create table if not exists public.sf_chat (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  circle text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  author_name text,
  author_photo text,
  body text not null check (char_length(body) between 1 and 500),
  hidden boolean not null default false
);
create index if not exists sf_chat_circle_idx on public.sf_chat (circle, created_at desc);
alter table public.sf_chat enable row level security;

drop policy if exists "chat read" on public.sf_chat;
drop policy if exists "chat post" on public.sf_chat;
drop policy if exists "chat own delete" on public.sf_chat;
drop policy if exists "admin all" on public.sf_chat;
create policy "chat read" on public.sf_chat for select to authenticated using (hidden = false and public.sf_in_circle(circle));
create policy "chat post" on public.sf_chat for insert to authenticated with check (user_id = auth.uid() and hidden = false and public.sf_in_circle(circle));
create policy "chat own delete" on public.sf_chat for delete to authenticated using (user_id = auth.uid());
create policy "admin all" on public.sf_chat for all to authenticated using (public.sf_is_admin()) with check (public.sf_is_admin());

-- let members report chat messages too
alter table public.sf_reports alter column post_id drop not null;
alter table public.sf_reports add column if not exists chat_id uuid references public.sf_chat(id) on delete cascade;

-- live updates
do $$ begin
  alter publication supabase_realtime add table public.sf_chat;
exception when duplicate_object then null; end $$;
