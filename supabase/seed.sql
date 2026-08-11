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

-- profile details (onboarded: seed runs after the migration backfill,
-- so demo users must set onboarding_complete themselves)
update public.profiles set ntrp = 4.0, bio = 'All-court player, USTA league.',
  home_area_label = 'Santa Monica', postal_code = '90403',
  area_center_lat = 34.0311, area_center_lng = -118.4896,
  rating_system = 'usta', rating_value = 4.0, onboarding_complete = true
  where id = '11111111-1111-1111-1111-111111111111';
update public.profiles set ntrp = 3.5, bio = 'Weekend warrior, big forehand.',
  home_area_label = 'Venice', postal_code = '90291',
  area_center_lat = 33.9925, area_center_lng = -118.4650,
  rating_system = 'usta', rating_value = 3.5, onboarding_complete = true
  where id = '22222222-2222-2222-2222-222222222222';
update public.profiles set ntrp = 4.5, bio = 'Former college player. Offers paid hits.',
  home_area_label = 'Santa Monica', postal_code = '90405',
  area_center_lat = 34.0093, area_center_lng = -118.4700,
  rating_system = 'usta', rating_value = 4.5, onboarding_complete = true,
  offers_paid_hits = true, paid_hit_rate_cents = 4000
  where id = '33333333-3333-3333-3333-333333333333';

-- ---------- review loop fixtures (local only) ----------
-- Carol is the dev coach: services, coach details, an upcoming
-- lesson listing (availability), past completed sessions, and
-- published reviews with one response. Bob keeps one ended,
-- unreviewed lesson so the review prompt is live for him.
update public.profiles set
  offers_lessons = true, lesson_rate_cents = 6500,
  bio = 'Former college player turned coach. I build technically sound, competitive players — and I keep sessions fun. Ten years on court between juniors, college tennis, and club coaching.'
  where id = '33333333-3333-3333-3333-333333333333';

insert into public.coach_details (profile_id, specialties, beginner_friendly, level_min, level_max, focus)
values ('33333333-3333-3333-3333-333333333333',
        array['Serve', 'Technique', 'Match strategy', 'Competitive preparation'],
        true, 2.5, 5.0, 'both');

insert into public.services (id, owner_id, listing_type, name, summary, details, duration_min, duration_max_min, price_cents, price_is_starting, levels_label, court_fee_policy, sort_order)
values
  ('aaaa0000-0000-0000-0000-000000000001', '33333333-3333-3333-3333-333333333333', 'lesson',
   'Private lesson', 'One-on-one technical and match development',
   'A focused hour on your biggest opportunity: we film one swing, pick two adjustments, and drill them until they hold up under pressure. You leave with homework you can actually do.',
   60, null, 6500, false, '2.5–5.0', 'Court fees not included — public courts are usually free or $8/hr.', 0),
  ('aaaa0000-0000-0000-0000-000000000002', '33333333-3333-3333-3333-333333333333', 'paid_hit',
   'Paid hitting session', 'Structured practice with a competitive player',
   'High-intensity hitting with purpose: patterns, depth targets, and serve+1 situations. Great between lessons or before league matches.',
   60, 90, 4000, true, '3.0–5.0', 'Court fees split if the court charges.', 1);

-- Past sessions: each needs a booked listing (window in the past)
-- plus the session + both participants. Direct inserts — seed only.
with lst as (
  insert into public.listings (id, owner_id, type, status, window_start, window_end,
                               duration_min, location_mode, court_id, price_cents, published_at)
  values
    ('bbbb0000-0000-0000-0000-000000000001', '33333333-3333-3333-3333-333333333333', 'lesson',  'booked',
     now() - interval '21 days', now() - interval '21 days' + interval '3 hours', 60, 'fixed_court',
     (select id from public.courts where source_ref = 'sm-reed-park'), 6500, now() - interval '22 days'),
    ('bbbb0000-0000-0000-0000-000000000002', '33333333-3333-3333-3333-333333333333', 'lesson',  'booked',
     now() - interval '10 days', now() - interval '10 days' + interval '3 hours', 60, 'fixed_court',
     (select id from public.courts where source_ref = 'sm-marine-park'), 6500, now() - interval '11 days'),
    ('bbbb0000-0000-0000-0000-000000000003', '33333333-3333-3333-3333-333333333333', 'paid_hit', 'booked',
     now() - interval '6 days', now() - interval '6 days' + interval '3 hours', 90, 'fixed_court',
     (select id from public.courts where source_ref = 'sm-reed-park'), 4000, now() - interval '7 days'),
    ('bbbb0000-0000-0000-0000-000000000004', '33333333-3333-3333-3333-333333333333', 'lesson',  'booked',
     now() - interval '2 days 12 hours', now() - interval '2 days 12 hours' + interval '3 hours', 60, 'fixed_court',
     (select id from public.courts where source_ref = 'sm-reed-park'), 6500, now() - interval '3 days')
  returning id
)
select count(*) from lst;

insert into public.sessions (id, listing_id, type, court_id, start_at, duration_min, price_cents, payment_state, status, completed_at)
values
  ('cccc0000-0000-0000-0000-000000000001', 'bbbb0000-0000-0000-0000-000000000001', 'lesson',
   (select id from public.courts where source_ref = 'sm-reed-park'),
   now() - interval '21 days', 60, 6500, 'paid', 'completed', now() - interval '21 days' + interval '2 hours'),
  ('cccc0000-0000-0000-0000-000000000002', 'bbbb0000-0000-0000-0000-000000000002', 'lesson',
   (select id from public.courts where source_ref = 'sm-marine-park'),
   now() - interval '10 days', 60, 6500, 'paid', 'completed', now() - interval '10 days' + interval '2 hours'),
  ('cccc0000-0000-0000-0000-000000000003', 'bbbb0000-0000-0000-0000-000000000003', 'paid_hit',
   (select id from public.courts where source_ref = 'sm-reed-park'),
   now() - interval '6 days', 90, 4000, 'paid', 'completed', now() - interval '6 days' + interval '2 hours'),
  ('cccc0000-0000-0000-0000-000000000004', 'bbbb0000-0000-0000-0000-000000000004', 'lesson',
   (select id from public.courts where source_ref = 'sm-reed-park'),
   now() - interval '2 days 12 hours', 60, 6500, 'paid', 'completed', now() - interval '2 days 12 hours' + interval '2 hours');

insert into public.session_participants (session_id, profile_id, role, during)
values
  ('cccc0000-0000-0000-0000-000000000001', '33333333-3333-3333-3333-333333333333', 'owner',
   tstzrange(now() - interval '21 days', now() - interval '21 days' + interval '60 minutes', '[)')),
  ('cccc0000-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'requester',
   tstzrange(now() - interval '21 days', now() - interval '21 days' + interval '60 minutes', '[)')),
  ('cccc0000-0000-0000-0000-000000000002', '33333333-3333-3333-3333-333333333333', 'owner',
   tstzrange(now() - interval '10 days', now() - interval '10 days' + interval '60 minutes', '[)')),
  ('cccc0000-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111', 'requester',
   tstzrange(now() - interval '10 days', now() - interval '10 days' + interval '60 minutes', '[)')),
  ('cccc0000-0000-0000-0000-000000000003', '33333333-3333-3333-3333-333333333333', 'owner',
   tstzrange(now() - interval '6 days', now() - interval '6 days' + interval '90 minutes', '[)')),
  ('cccc0000-0000-0000-0000-000000000003', '22222222-2222-2222-2222-222222222222', 'requester',
   tstzrange(now() - interval '6 days', now() - interval '6 days' + interval '90 minutes', '[)')),
  ('cccc0000-0000-0000-0000-000000000004', '33333333-3333-3333-3333-333333333333', 'owner',
   tstzrange(now() - interval '2 days 12 hours', now() - interval '2 days 12 hours' + interval '60 minutes', '[)')),
  ('cccc0000-0000-0000-0000-000000000004', '22222222-2222-2222-2222-222222222222', 'requester',
   tstzrange(now() - interval '2 days 12 hours', now() - interval '2 days 12 hours' + interval '60 minutes', '[)'));

-- Published reviews (+ one response). Session 4 stays unreviewed so
-- bob's Schedule shows a live "Review coach" prompt.
insert into public.reviews (id, session_id, reviewer_id, reviewee_id, service_id, service_type,
                            rating, public_tags, written_review, would_book_again,
                            status, submitted_at, published_at, editable_until)
values
  ('dddd0000-0000-0000-0000-000000000001', 'cccc0000-0000-0000-0000-000000000001',
   '11111111-1111-1111-1111-111111111111', '33333333-3333-3333-3333-333333333333',
   'aaaa0000-0000-0000-0000-000000000001', 'lesson', 5,
   array['Clear instruction', 'On time', 'Encouraging'],
   'Carol spotted what was breaking down in my serve within ten minutes and gave me two adjustments I could use immediately. Best hour I''ve spent on my game this year.',
   'yes', 'published', now() - interval '20 days', now() - interval '20 days', now() - interval '20 days' + interval '24 hours'),
  ('dddd0000-0000-0000-0000-000000000002', 'cccc0000-0000-0000-0000-000000000002',
   '11111111-1111-1111-1111-111111111111', '33333333-3333-3333-3333-333333333333',
   'aaaa0000-0000-0000-0000-000000000001', 'lesson', 4,
   array['Knowledgeable', 'Personalized session'],
   'Really sharp eye for technique. We ran long on drills and a little short on match play, but I left with clear homework.',
   'yes', 'published', now() - interval '9 days', now() - interval '9 days', now() - interval '9 days' + interval '24 hours'),
  ('dddd0000-0000-0000-0000-000000000003', 'cccc0000-0000-0000-0000-000000000003',
   '22222222-2222-2222-2222-222222222222', '33333333-3333-3333-3333-333333333333',
   'aaaa0000-0000-0000-0000-000000000002', 'paid_hit', 5,
   array['Great hitting partner', 'Good value', 'On time'],
   'Exactly the practice I needed before league. Heavy pace, honest feedback between games, zero wasted time.',
   'yes', 'published', now() - interval '5 days', now() - interval '5 days', now() - interval '5 days' + interval '24 hours');

insert into public.review_responses (review_id, author_id, body, status, published_at, editable_until)
values ('dddd0000-0000-0000-0000-000000000001', '33333333-3333-3333-3333-333333333333',
        'Thank you, Alice — you put in the work. Keep that toss out in front and the rest follows.',
        'published', now() - interval '19 days', now() - interval '19 days' + interval '24 hours');

-- Upcoming availability: one active lesson listing for the profile page.
insert into public.listings (owner_id, type, status, window_start, window_end,
                             duration_min, location_mode, court_id, price_cents,
                             level_min, level_max, description, published_at)
values ('33333333-3333-3333-3333-333333333333', 'lesson', 'active',
        date_trunc('hour', now()) + interval '1 day' + interval '2 hours',
        date_trunc('hour', now()) + interval '1 day' + interval '5 hours',
        60, 'fixed_court',
        (select id from public.courts where source_ref = 'sm-reed-park'), 6500,
        2.5, 5.0, 'Private lessons — serve tune-ups a specialty.', now());
