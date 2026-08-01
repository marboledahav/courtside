-- ============================================================
-- Proof of the core product loop, end to end, against local db.
-- Simulates alice/bob/carol as authenticated users (RLS enforced)
-- and verifies every MVP invariant. Run via scripts/prove_loop.sh.
--
--   sign up -> post availability -> discover on map -> request ->
--   accept -> session in My Hits -> complete -> Connections ->
--   rebook (with counter-offer) -> expiry
-- ============================================================

\set ON_ERROR_STOP on
set client_min_messages to notice;

-- ---------- test harness ----------
create function pg_temp.login(u uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', u::text, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;

create function pg_temp.ok(pass boolean, label text) returns void language plpgsql as $$
begin
  if pass is distinct from true then raise exception 'FAIL: %', label; end if;
  raise notice 'PASS: %', label;
end $$;

create function pg_temp.expect_error(cmd text, want text) returns void language plpgsql as $$
begin
  execute cmd;
  raise exception 'FAIL: expected error [%] but call succeeded', want;
exception
  when others then
    if sqlerrm = want then
      raise notice 'PASS: correctly rejected with [%]', want;
    elsif left(sqlerrm, 5) = 'FAIL:' then
      raise;
    else
      raise exception 'FAIL: expected [%] got [%]', want, sqlerrm;
    end if;
end $$;

-- ---------- constants ----------
do $$
declare
  base timestamptz := date_trunc('hour', now()) + interval '1 day';
begin
  perform set_config('test.alice', '11111111-1111-1111-1111-111111111111', false);
  perform set_config('test.bob',   '22222222-2222-2222-2222-222222222222', false);
  perform set_config('test.carol', '33333333-3333-3333-3333-333333333333', false);
  perform set_config('test.base',  base::text, false);
  perform set_config('test.court_reed',
    (select id::text from courts where name like 'Reed%'), false);
  perform set_config('test.court_memorial',
    (select id::text from courts where name like 'Memorial%'), false);
  perform set_config('test.court_penmar',
    (select id::text from courts where name like 'Penmar%'), false);
  perform set_config('test.court_douglas',
    (select id::text from courts where name like 'Douglas%'), false);
end $$;

-- ============================================================
\echo ''
\echo '--- Phase 1: signup (seed) created profiles'
begin;
do $$
begin
  perform pg_temp.ok(
    (select count(*) from profiles where id in (
      current_setting('test.alice')::uuid,
      current_setting('test.bob')::uuid,
      current_setting('test.carol')::uuid)) = 3,
    'auth signup trigger created 3 profiles');
  perform pg_temp.ok((select count(*) >= 6 from courts), 'court directory seeded');
end $$;
commit;

-- ============================================================
\echo ''
\echo '--- Phase 2: alice posts availability (fixed court), bob discovers it'
begin;
do $$
declare
  base timestamptz := current_setting('test.base')::timestamptz;
  v_listing uuid;
begin
  perform pg_temp.login(current_setting('test.alice')::uuid);
  v_listing := public.create_listing(
    p_type          => 'free_hit',
    p_window_start  => base,
    p_window_end    => base + interval '3 hours',
    p_duration_min  => 90,
    p_location_mode => 'fixed_court',
    p_court_id      => current_setting('test.court_reed')::uuid,
    p_level_min     => 3.5,
    p_level_max     => 4.5,
    p_description   => 'Solid rally practice, happy to play sets.');
  perform set_config('test.listing1', v_listing::text, false);
  perform pg_temp.ok(
    (select status = 'active' and published_at is not null
       from listings where id = v_listing),
    'listing published as active');
end $$;
commit;

begin;
do $$
declare v_listing uuid := current_setting('test.listing1')::uuid;
begin
  perform pg_temp.login(current_setting('test.bob')::uuid);
  perform pg_temp.ok(
    (select count(*) from listings_map where id = v_listing) = 1,
    'bob sees the listing on the Explore map');
  perform pg_temp.ok(
    (select owner_name = 'Alice Baseline' and court_name like 'Reed%'
       and display_point is not null
       from listings_map where id = v_listing),
    'map annotation carries owner, court, and display point');
end $$;
commit;

-- ============================================================
\echo ''
\echo '--- Phase 3: requests — self-request blocked, dup blocked, two pending'
begin;
do $$
declare
  base timestamptz := current_setting('test.base')::timestamptz;
  v_req uuid;
begin
  perform pg_temp.login(current_setting('test.alice')::uuid);
  perform pg_temp.expect_error(
    format('select public.create_request(%L, %L)',
           current_setting('test.listing1'), base),
    'cannot_request_own_listing');

  perform pg_temp.login(current_setting('test.bob')::uuid);
  v_req := public.create_request(
    current_setting('test.listing1')::uuid,
    base + interval '30 minutes',
    null,
    'Down for sets after a warmup?');
  perform set_config('test.req_bob1', v_req::text, false);
  perform pg_temp.expect_error(
    format('select public.create_request(%L, %L)',
           current_setting('test.listing1'), base + interval '60 minutes'),
    'request_already_pending');

  perform pg_temp.login(current_setting('test.carol')::uuid);
  v_req := public.create_request(
    current_setting('test.listing1')::uuid, base, null, null);
  perform set_config('test.req_carol1', v_req::text, false);
end $$;
commit;

begin;
do $$
begin
  perform pg_temp.login(current_setting('test.alice')::uuid);
  perform pg_temp.ok(
    (select count(*) from requests
      where listing_id = current_setting('test.listing1')::uuid
        and status = 'pending') = 2,
    'owner sees both pending requests');
  perform pg_temp.login(current_setting('test.bob')::uuid);
  perform pg_temp.ok(
    (select count(*) from requests
      where listing_id = current_setting('test.listing1')::uuid) = 1,
    'requester sees only their own request (RLS)');
end $$;
commit;

-- ============================================================
\echo ''
\echo '--- Phase 4: accept — session created, listing booked, siblings expired'
begin;
do $$
declare v_session uuid;
begin
  perform pg_temp.login(current_setting('test.alice')::uuid);
  v_session := public.accept_request(current_setting('test.req_bob1')::uuid);
  perform set_config('test.session1', v_session::text, false);

  perform pg_temp.ok(
    (select status = 'confirmed' and payment_state = 'not_required'
       from sessions where id = v_session),
    'session confirmed, no payment required for free hit');
  perform pg_temp.ok(
    (select status = 'booked' from listings
      where id = current_setting('test.listing1')::uuid),
    'listing became booked');
  perform pg_temp.ok(
    (select status = 'expired' from requests
      where id = current_setting('test.req_carol1')::uuid),
    'sibling pending request auto-expired');
end $$;
commit;

begin;
do $$
begin
  perform pg_temp.login(current_setting('test.bob')::uuid);
  perform pg_temp.ok(
    (select other_name = 'Alice Baseline' and my_role = 'requester'
       from my_hits where id = current_setting('test.session1')::uuid),
    'session appears in bob''s My Hits with counterparty');
  perform pg_temp.ok(
    (select count(*) from listings_map
      where id = current_setting('test.listing1')::uuid) = 0,
    'booked listing left the map');

  perform pg_temp.login(current_setting('test.carol')::uuid);
  perform pg_temp.ok(
    (select count(*) from my_hits
      where id = current_setting('test.session1')::uuid) = 0,
    'non-participant cannot see the session (RLS)');
end $$;
commit;

-- ============================================================
\echo ''
\echo '--- Phase 5: double-booking is impossible'
begin;
do $$
declare
  base timestamptz := current_setting('test.base')::timestamptz;
  v_listing uuid; v_req uuid;
begin
  perform pg_temp.login(current_setting('test.carol')::uuid);
  v_listing := public.create_listing(
    p_type          => 'free_hit',
    p_window_start  => base,
    p_window_end    => base + interval '3 hours',
    p_duration_min  => 90,
    p_location_mode => 'fixed_court',
    p_court_id      => current_setting('test.court_memorial')::uuid);
  perform set_config('test.listing2', v_listing::text, false);

  -- bob already has 10:00-11:30 booked; this would be 10:30-12:00
  perform pg_temp.login(current_setting('test.bob')::uuid);
  v_req := public.create_request(v_listing, base + interval '60 minutes');
  perform set_config('test.req_bob2', v_req::text, false);

  perform pg_temp.login(current_setting('test.carol')::uuid);
  perform pg_temp.expect_error(
    format('select public.accept_request(%L)', v_req),
    'schedule_conflict');
end $$;
commit;

-- ============================================================
\echo ''
\echo '--- Phase 6: flexible area — privacy + geographic validation'
begin;
do $$
declare
  base timestamptz := current_setting('test.base')::timestamptz;
  v_listing uuid; v_req uuid;
begin
  perform pg_temp.login(current_setting('test.carol')::uuid);
  v_listing := public.create_listing(
    p_type          => 'paid_hit',
    p_window_start  => base,
    p_window_end    => base + interval '3 hours',
    p_duration_min  => 60,
    p_location_mode => 'flexible_area',
    p_area_lng      => -118.4566,
    p_area_lat      => 33.9976,
    p_area_radius_m => 2000,
    p_price_cents   => 4000,
    p_description   => 'Hitting partner, my side of Venice.');
  perform set_config('test.listing3', v_listing::text, false);
end $$;
commit;

begin;
do $$
declare v_listing uuid := current_setting('test.listing3')::uuid;
begin
  -- as postgres: the stored public point must differ from the exact point
  perform pg_temp.ok(
    (select extensions.st_astext(lp.area_exact_point::extensions.geometry)
         <> extensions.st_astext(l.area_public_point::extensions.geometry)
       from listings l join listing_private lp on lp.listing_id = l.id
      where l.id = v_listing),
    'public map point is fuzzed away from exact point');

  perform pg_temp.login(current_setting('test.bob')::uuid);
  perform pg_temp.ok(
    (select count(*) from listing_private where listing_id = v_listing) = 0,
    'exact point unreadable by other users (RLS)');
  perform pg_temp.ok(
    (select count(*) from listings_map where id = v_listing) = 1,
    'flexible listing on map via fuzzed point');

  -- Douglas Park is ~5 km away; area allows 2 km (+1 km slop)
  perform pg_temp.expect_error(
    format('select public.create_request(%L, %L, %L)',
           v_listing,
           current_setting('test.base')::timestamptz + interval '15 minutes',
           current_setting('test.court_douglas')),
    'court_outside_area');

  perform pg_temp.login(current_setting('test.bob')::uuid);
  perform set_config('test.req_bob3',
    public.create_request(
      v_listing,
      current_setting('test.base')::timestamptz + interval '15 minutes',
      current_setting('test.court_penmar')::uuid)::text, false);
  perform public.withdraw_request(current_setting('test.req_bob3')::uuid);
  perform pg_temp.ok(
    (select status = 'withdrawn' from requests
      where id = current_setting('test.req_bob3')::uuid),
    'requester can withdraw a pending request');

  perform pg_temp.login(current_setting('test.carol')::uuid);
  perform public.close_listing(v_listing);
  perform pg_temp.ok(
    (select status = 'closed' from listings where id = v_listing),
    'owner can close a listing');
end $$;
commit;

-- ============================================================
\echo ''
\echo '--- Phase 7: complete session -> Connections'
begin;
do $$
declare v_session uuid := current_setting('test.session1')::uuid;
begin
  -- time machine (as postgres): move the confirmed session into the past
  update sessions set start_at = start_at - interval '2 days' where id = v_session;
  update session_participants
     set during = tstzrange(lower(during) - interval '2 days',
                            upper(during) - interval '2 days', '[)')
   where session_id = v_session;

  perform pg_temp.login(current_setting('test.bob')::uuid);
  perform public.complete_session(v_session);
  perform pg_temp.ok(
    (select status = 'completed' and completed_at is not null
       from sessions where id = v_session),
    'session marked completed');

  perform pg_temp.login(current_setting('test.alice')::uuid);
  perform pg_temp.ok(
    (select completed_sessions = 1 and display_name = 'Bob Netrusher'
       from connections
      where other_id = current_setting('test.bob')::uuid),
    'bob appears in alice''s Connections');
  perform pg_temp.login(current_setting('test.bob')::uuid);
  perform pg_temp.ok(
    (select completed_sessions = 1 from connections
      where other_id = current_setting('test.alice')::uuid),
    'alice appears in bob''s Connections');
end $$;
commit;

-- ============================================================
\echo ''
\echo '--- Phase 8: rebook — draft -> publish, counter-offer, requester accepts'
begin;
do $$
declare
  win4 timestamptz := current_setting('test.base')::timestamptz + interval '1 day';
  v_listing uuid; v_req uuid; v_session uuid;
begin
  perform set_config('test.win4', win4::text, false);

  perform pg_temp.login(current_setting('test.alice')::uuid);
  v_listing := public.create_listing(
    p_type          => 'free_hit',
    p_window_start  => win4,
    p_window_end    => win4 + interval '3 hours',
    p_duration_min  => 90,
    p_location_mode => 'fixed_court',
    p_court_id      => current_setting('test.court_reed')::uuid,
    p_publish       => false);
  perform set_config('test.listing4', v_listing::text, false);

  perform pg_temp.login(current_setting('test.bob')::uuid);
  perform pg_temp.ok(
    (select count(*) from listings_map where id = v_listing) = 0,
    'draft listing is not on the map');
  perform pg_temp.ok(
    (select count(*) from listings where id = v_listing) = 0,
    'draft listing invisible to others entirely (RLS)');

  perform pg_temp.login(current_setting('test.alice')::uuid);
  perform public.publish_listing(v_listing);

  perform pg_temp.login(current_setting('test.bob')::uuid);
  v_req := public.create_request(v_listing, win4, null, 'Rematch?');
  perform set_config('test.req_bob4', v_req::text, false);

  -- alice counters +30 min; now only bob may accept
  perform pg_temp.login(current_setting('test.alice')::uuid);
  perform public.counter_request(v_req, win4 + interval '30 minutes');
  perform pg_temp.expect_error(
    format('select public.accept_request(%L)', v_req),
    'not_authorized');

  perform pg_temp.login(current_setting('test.bob')::uuid);
  v_session := public.accept_request(v_req);
  perform set_config('test.session2', v_session::text, false);
  perform pg_temp.ok(
    (select start_at = win4 + interval '30 minutes' from sessions where id = v_session),
    'session uses the countered time');
end $$;
commit;

begin;
do $$
declare v_session uuid := current_setting('test.session2')::uuid;
begin
  update sessions set start_at = start_at - interval '4 days' where id = v_session;
  update session_participants
     set during = tstzrange(lower(during) - interval '4 days',
                            upper(during) - interval '4 days', '[)')
   where session_id = v_session;

  perform pg_temp.login(current_setting('test.alice')::uuid);
  perform public.complete_session(v_session);
  perform pg_temp.ok(
    (select completed_sessions = 2 from connections
      where other_id = current_setting('test.bob')::uuid),
    'rebooked session counted — Connections shows 2 completed');
end $$;
commit;

-- ============================================================
\echo ''
\echo '--- Phase 9: expiry sweep'
begin;
do $$
declare v_listing uuid := current_setting('test.listing2')::uuid;
begin
  -- time machine: carol's unbooked listing window has passed
  update listings
     set window_start = window_start - interval '3 days',
         window_end   = window_end   - interval '3 days'
   where id = v_listing;

  perform public.expire_stale();

  perform pg_temp.ok(
    (select status = 'expired' from listings where id = v_listing),
    'listing expired after its window ended');
  perform pg_temp.ok(
    (select status = 'expired' from requests
      where id = current_setting('test.req_bob2')::uuid),
    'pending request on expired listing also expired');
end $$;
commit;

\echo ''
\echo '=============================================='
\echo '  ALL CHECKS PASSED — core loop proven in SQL'
\echo '=============================================='
