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

-- ============================================================
\echo ''
\echo '--- Phase 10: post-session reviews'

-- Helper: carol posts a paid listing, the client books it, and the
-- session is time-machined into the past so it reads as ended.
begin;
create function pg_temp.mk_past_session(
  p_client uuid, p_type listing_type, p_start timestamptz, p_days_ago int
) returns uuid language plpgsql as $$
declare
  v_carol   uuid := current_setting('test.carol')::uuid;
  v_listing uuid;
  v_req     uuid;
  v_session uuid;
begin
  perform pg_temp.login(v_carol);
  v_listing := public.create_listing(
    p_type          => p_type,
    p_window_start  => p_start,
    p_window_end    => p_start + interval '3 hours',
    p_duration_min  => 60,
    p_location_mode => 'fixed_court',
    p_court_id      => current_setting('test.court_reed')::uuid,
    p_price_cents   => 5000);
  perform pg_temp.login(p_client);
  v_req := public.create_request(v_listing, p_start);
  perform pg_temp.login(v_carol);
  v_session := public.accept_request(v_req);
  perform set_config('role', 'postgres', true);
  update sessions set start_at = now() - make_interval(days => p_days_ago) where id = v_session;
  return v_session;
end $$;
commit;

begin;
do $$
declare
  v_alice uuid := current_setting('test.alice')::uuid;
  v_bob   uuid := current_setting('test.bob')::uuid;
  v_carol uuid := current_setting('test.carol')::uuid;
  base    timestamptz := current_setting('test.base')::timestamptz;
  e record;
begin
  -- a free hit never opens the public coach review path
  perform pg_temp.login(v_alice);
  select * into e from public.review_eligibility(current_setting('test.session1')::uuid);
  perform pg_temp.ok(e.eligible = false and e.reason = 'not_provider_session',
    'free-hit session is not coach-reviewable');

  -- an upcoming paid session is not reviewable until it ends
  perform set_config('test.rs1',
    pg_temp.mk_past_session(v_bob, 'paid_hit', base + interval '2 days', 3)::text, false);
  perform set_config('test.rs2',
    pg_temp.mk_past_session(v_bob, 'paid_hit', base + interval '2 days 4 hours', 2)::text, false);
  perform set_config('test.rs3',
    pg_temp.mk_past_session(v_alice, 'lesson', base + interval '3 days', 2)::text, false);
  perform set_config('test.rs4',
    pg_temp.mk_past_session(v_bob, 'paid_hit', base + interval '3 days 4 hours', 1)::text, false);
  perform set_config('test.rs5',
    pg_temp.mk_past_session(v_bob, 'paid_hit', base + interval '4 days', 3)::text, false);
end $$;
commit;

begin;
do $$
declare
  v_bob   uuid := current_setting('test.bob')::uuid;
  v_carol uuid := current_setting('test.carol')::uuid;
  v_rs1   uuid := current_setting('test.rs1')::uuid;
  e record;
  v_before int;
  v_star5  int;
  v_review uuid;
  v_outcome uuid;
  v_outcome2 uuid;
begin
  select review_count, star5 into v_before, v_star5
    from coach_review_stats where coach_id = v_carol;
  perform set_config('test.stats_before', v_before::text, false);

  -- provider can't review their own client; client is eligible
  perform pg_temp.login(v_carol);
  select * into e from public.review_eligibility(v_rs1);
  perform pg_temp.ok(e.eligible = false and e.reason = 'reviewer_is_provider',
    'the provider cannot review the client');

  perform pg_temp.login(v_bob);
  select * into e from public.review_eligibility(v_rs1);
  perform pg_temp.ok(e.eligible and e.reviewee_id = v_carol,
    'ended paid session is review-eligible for the client');

  -- outcome first, then review; outcome upserts cleanly
  v_outcome := public.submit_session_outcome(v_rs1, 'completed_with_changes', 'different_court', null);
  v_outcome2 := public.submit_session_outcome(v_rs1, 'completed_as_planned', null, null);
  perform pg_temp.ok(v_outcome = v_outcome2
    and (select count(*) from session_outcomes where session_id = v_rs1 and participant_id = v_bob) = 1,
    'session outcome upserts to one row per participant');

  v_review := public.submit_review(v_rs1, 5,
    array['Great hitting partner', 'On time'], '{}', 'Sharp, punctual, heavy ball. Would book again without thinking.', 'yes');
  perform set_config('test.review1', v_review::text, false);
  perform pg_temp.ok(
    (select status = 'published' and published_at is not null from reviews where id = v_review),
    'clean review publishes immediately');
  perform pg_temp.ok(
    (select payment_state = 'pending' from sessions where id = v_rs1),
    'review never touches the payout state');

  perform pg_temp.expect_error(
    format('select public.submit_review(%L, 4, ''{}'', ''{}'', null, ''yes'')', v_rs1),
    'already_reviewed');
end $$;
commit;

begin;
do $$
declare
  v_alice uuid := current_setting('test.alice')::uuid;
  v_bob   uuid := current_setting('test.bob')::uuid;
  v_carol uuid := current_setting('test.carol')::uuid;
  v_before int := current_setting('test.stats_before')::int;
  v_review2 uuid;
  v_review3 uuid;
begin
  -- moderation: contact info holds the review instead of publishing
  perform pg_temp.login(v_bob);
  v_review2 := public.submit_review(current_setting('test.rs2')::uuid, 5, '{}', '{}',
    'Great session, text me at 310-555-0187 to set up more.', 'yes');
  perform pg_temp.ok(
    (select status = 'pending_moderation' and published_at is null
       from reviews where id = v_review2),
    'contact info holds a review for moderation');

  -- low ratings keep every tag private — no public badges
  perform pg_temp.login(v_alice);
  v_review3 := public.submit_review(current_setting('test.rs3')::uuid, 2,
    array['Arrived late'], '{}', null, 'no');
  perform pg_temp.ok(
    (select public_tags = '{}' and 'Arrived late' = any(private_tags)
       from reviews where id = v_review3),
    'low-rating tags are recorded privately, never as public badges');

  -- aggregates: only the two published reviews count
  perform pg_temp.ok(
    (select review_count = v_before + 2 from coach_review_stats where coach_id = v_carol),
    'held-for-moderation review is excluded from aggregates');
  perform pg_temp.ok(
    (select not ('Arrived late' = any(top_tags)) from coach_review_stats where coach_id = v_carol),
    'private tags never surface in frequently-mentioned');
end $$;
commit;

begin;
do $$
declare
  v_alice  uuid := current_setting('test.alice')::uuid;
  v_bob    uuid := current_setting('test.bob')::uuid;
  v_carol  uuid := current_setting('test.carol')::uuid;
  v_review uuid := current_setting('test.review1')::uuid;
  v_resp   uuid;
begin
  -- the public surface exposes no private columns at all
  perform pg_temp.ok(
    not exists (select 1 from information_schema.columns
                where table_name = 'coach_reviews_public'
                  and column_name in ('would_book_again', 'private_tags', 'session_id')),
    'public review view structurally omits private fields');

  perform pg_temp.login(v_alice);
  perform pg_temp.ok(
    (select count(*) from coach_reviews_public where id = v_review) = 1,
    'strangers read published reviews through the public view');
  perform pg_temp.ok(
    (select reviewer_name = 'Bob N.' from coach_reviews_public where id = v_review),
    'reviewer identity abbreviates to first name + initial');
  perform pg_temp.ok(
    (select count(*) from coach_reviews_public
      where coach_id = v_carol and written_review like '%310-555%') = 0,
    'held review is invisible to the public');

  -- only the reviewed coach may respond, and only once
  perform pg_temp.expect_error(
    format('select public.respond_to_review(%L, ''Thanks!'')', v_review),
    'not_authorized');
  perform pg_temp.login(v_carol);
  v_resp := public.respond_to_review(v_review, 'Thank you, Bob — great pace out there. See you before league.');
  perform pg_temp.expect_error(
    format('select public.respond_to_review(%L, ''Again!'')', v_review),
    'already_responded');
  perform pg_temp.login(v_alice);
  perform pg_temp.ok(
    (select response_body is not null from coach_reviews_public where id = v_review),
    'published coach response rides along on the public review');

  -- reports register once per reporter and never auto-remove
  perform public.report_review(v_review, 'unrelated', 'Testing the report path.');
  perform pg_temp.expect_error(
    format('select public.report_review(%L, ''unrelated'', null)', v_review),
    'already_reported');
  perform pg_temp.ok(
    (select count(*) from coach_reviews_public where id = v_review) = 1,
    'a report does not remove the review');
end $$;
commit;

begin;
do $$
declare
  v_bob   uuid := current_setting('test.bob')::uuid;
  v_carol uuid := current_setting('test.carol')::uuid;
  v_rs4   uuid := current_setting('test.rs4')::uuid;
  v_rs5   uuid := current_setting('test.rs5')::uuid;
  e record;
begin
  -- cancelled sessions route to resolution, not review
  perform pg_temp.login(v_carol);
  perform public.cancel_session(v_rs4);
  perform pg_temp.login(v_bob);
  select * into e from public.review_eligibility(v_rs4);
  perform pg_temp.ok(e.eligible = false and e.reason = 'session_cancelled',
    'cancelled session is not reviewable');

  -- blocking cuts off new review interaction both ways
  perform public.block_user(v_carol);
  select * into e from public.review_eligibility(v_rs5);
  perform pg_temp.ok(e.eligible = false and e.reason = 'blocked',
    'blocked pair cannot start a review');
  perform public.unblock_user(v_carol);
  select * into e from public.review_eligibility(v_rs5);
  perform pg_temp.ok(e.eligible, 'unblocking restores eligibility');

  -- a reported no-show closes the review path and frees the slot
  perform public.report_no_show(v_rs5);
  select * into e from public.review_eligibility(v_rs5);
  perform pg_temp.ok(e.eligible = false and e.reason = 'session_no_show',
    'no-show session is not reviewable');

  -- schedule prompts reflect review state
  perform pg_temp.ok(
    exists (select 1 from my_review_prompts
            where session_id = current_setting('test.rs1')::uuid and review_submitted),
    'review prompt shows the submitted state');
end $$;
commit;

begin;
do $$
declare
  v_carol  uuid := current_setting('test.carol')::uuid;
  v_review uuid := current_setting('test.review1')::uuid;
  v_count  int;
begin
  -- admin hide (direct update as postgres) drops the review from
  -- every public surface and every aggregate
  select review_count into v_count from coach_review_stats where coach_id = v_carol;
  update reviews set status = 'hidden', moderation_reason = 'admin_test' where id = v_review;
  perform pg_temp.ok(
    (select review_count = v_count - 1 from coach_review_stats where coach_id = v_carol),
    'hidden review leaves the aggregates');
  perform pg_temp.login(current_setting('test.alice')::uuid);
  perform pg_temp.ok(
    (select count(*) from coach_reviews_public where id = v_review) = 0,
    'hidden review leaves the public view');
end $$;
commit;

\echo ''
\echo '=============================================='
\echo '  ALL CHECKS PASSED — core loop proven in SQL'
\echo '=============================================='
