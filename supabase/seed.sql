-- ============================================================
-- Local dev seed. Runs on `supabase db reset`. LOCAL ONLY.
-- Courts: real Santa Monica / Venice locations with APPROXIMATE
-- coordinates — dev fixtures, to be replaced by the OSM import.
-- Users: alice / bob / carol @dev.local, password `password123`.
-- ============================================================

set search_path = public, extensions;

-- ---------- courts ----------
-- source_ref values match scripts/seed_courts_prod.sql, so running the
-- production seed locally UPDATES these rows instead of duplicating
-- them (duplicate names break prove_loop's court lookups).
insert into public.courts (name, address, location, access, indoor, surface, court_count, lights, tier, source, source_ref)
values
  ('Reed Park Tennis Courts', '1133 7th St, Santa Monica, CA',
   st_setsrid(st_makepoint(-118.4936, 34.0225), 4326)::geography,
   'public', false, 'hard', 6, true,  'curated', 'seed', 'sm-reed-park'),
  ('Memorial Park Tennis Courts', '1401 Olympic Blvd, Santa Monica, CA',
   st_setsrid(st_makepoint(-118.4700, 34.0195), 4326)::geography,
   'public', false, 'hard', 4, true,  'curated', 'seed', 'sm-memorial-park'),
  ('Douglas Park Tennis Courts', '2439 Wilshire Blvd, Santa Monica, CA',
   st_setsrid(st_makepoint(-118.4726, 34.0397), 4326)::geography,
   'public', false, 'hard', null, null, 'imported', 'seed', 'sm-douglas-park'),
  ('Marine Park Tennis Courts', '1406 Marine St, Santa Monica, CA',
   st_setsrid(st_makepoint(-118.4525, 33.9986), 4326)::geography,
   'public', false, 'hard', 4, true,  'imported', 'seed', 'sm-marine-park'),
  ('Penmar Recreation Center', '1341 Lake St, Venice, CA',
   st_setsrid(st_makepoint(-118.4566, 33.9976), 4326)::geography,
   'public', false, 'hard', null, null, 'imported', 'seed', 'venice-penmar'),
  ('Ocean View Park Tennis Courts', '2701 Barnard Way, Santa Monica, CA',
   st_setsrid(st_makepoint(-118.4885, 34.0000), 4326)::geography,
   'public', false, 'hard', 3, false, 'imported', 'seed', 'sm-ocean-view-park');

-- ---------- test users (local only) ----------
-- Inserting into auth.users fires handle_new_user -> profiles rows.
insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change, email_change_token_new
) values
  ('00000000-0000-0000-0000-000000000000', '11111111-1111-1111-1111-111111111111',
   'authenticated', 'authenticated', 'alice@dev.local',
   extensions.crypt('password123', extensions.gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}'::jsonb,
   '{"display_name":"Alice Baseline"}'::jsonb, now(), now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', '22222222-2222-2222-2222-222222222222',
   'authenticated', 'authenticated', 'bob@dev.local',
   extensions.crypt('password123', extensions.gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}'::jsonb,
   '{"display_name":"Bob Netrusher"}'::jsonb, now(), now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', '33333333-3333-3333-3333-333333333333',
   'authenticated', 'authenticated', 'carol@dev.local',
   extensions.crypt('password123', extensions.gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}'::jsonb,
   '{"display_name":"Carol Slice"}'::jsonb, now(), now(), '', '', '', '');

insert into auth.identities (id, user_id, provider_id, identity_data, provider,
                             last_sign_in_at, created_at, updated_at)
select gen_random_uuid(), u.id, u.id::text,
       jsonb_build_object('sub', u.id::text, 'email', u.email),
       'email', now(), now(), now()
from auth.users u
where u.email like '%@dev.local';

-- profile details
update public.profiles set ntrp = 4.0, bio = 'All-court player, USTA league.',
  home_area_label = 'Santa Monica' where id = '11111111-1111-1111-1111-111111111111';
update public.profiles set ntrp = 3.5, bio = 'Weekend warrior, big forehand.',
  home_area_label = 'Venice' where id = '22222222-2222-2222-2222-222222222222';
update public.profiles set ntrp = 4.5, bio = 'Former college player. Offers paid hits.',
  home_area_label = 'Santa Monica', offers_paid_hits = true, paid_hit_rate_cents = 4000
  where id = '33333333-3333-3333-3333-333333333333';
