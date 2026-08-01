-- ============================================================
-- Demo state for local development. Run after `supabase db reset`:
--   psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -f scripts/demo_state.sql
-- Creates, via the real RPCs:
--   * alice: active free-hit listing tomorrow at Reed Park
--   * bob:   pending request on it (incoming for alice)
--   * carol: active paid-hit listing tomorrow at Marine Park
-- Plus one completed alice+bob session last week (Connections data).
-- ============================================================

\set ON_ERROR_STOP on

create or replace function pg_temp.login(u uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', u::text, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;

do $$
begin
  perform set_config('demo.reed',     (select id::text from courts where name like 'Reed%'), false);
  perform set_config('demo.marine',   (select id::text from courts where name like 'Marine%'), false);
  perform set_config('demo.memorial', (select id::text from courts where name like 'Memorial%'), false);
end $$;

-- alice posts availability tomorrow 10:00-13:00 ET (14:00 UTC), 90 min, Reed Park
begin;
do $$
declare v uuid;
begin
  perform pg_temp.login('11111111-1111-1111-1111-111111111111');
  v := public.create_listing(
    p_type => 'free_hit',
    p_window_start => now()::date + interval '1 day 14 hours',
    p_window_end   => now()::date + interval '1 day 17 hours',
    p_duration_min => 90,
    p_location_mode => 'fixed_court',
    p_court_id => current_setting('demo.reed')::uuid,
    p_level_min => 3.5, p_level_max => 4.5,
    p_description => 'Solid rally practice, happy to play sets after.');
  perform set_config('demo.listing_alice', v::text, false);
end $$;
commit;

-- bob requests 10:30
begin;
do $$
begin
  perform pg_temp.login('22222222-2222-2222-2222-222222222222');
  perform public.create_request(
    current_setting('demo.listing_alice')::uuid,
    (now()::date + interval '1 day 14 hours 30 minutes'),
    null,
    'Rematch after last week? I''ll bring balls.');
end $$;
commit;

-- carol posts a paid hit tomorrow 9:00-12:00 ET at Marine Park
begin;
do $$
declare v uuid;
begin
  perform pg_temp.login('33333333-3333-3333-3333-333333333333');
  v := public.create_listing(
    p_type => 'paid_hit',
    p_window_start => now()::date + interval '1 day 13 hours',
    p_window_end   => now()::date + interval '1 day 16 hours',
    p_duration_min => 60,
    p_location_mode => 'fixed_court',
    p_court_id => current_setting('demo.marine')::uuid,
    p_level_min => 3.0, p_level_max => 5.5,
    p_price_cents => 4000,
    p_description => 'Former college player — consistent pace, targets, match play.');
end $$;
commit;

-- one completed session last week (alice + bob at Memorial) -> Connections
do $$
declare
  v_listing uuid; v_session uuid;
  v_start timestamptz := now()::date - interval '7 days' + interval '14 hours';
begin
  insert into listings (owner_id, type, status, window_start, window_end,
                        duration_min, location_mode, court_id, published_at)
  values ('11111111-1111-1111-1111-111111111111', 'free_hit', 'booked',
          v_start, v_start + interval '3 hours', 90, 'fixed_court',
          current_setting('demo.memorial')::uuid, v_start - interval '1 day')
  returning id into v_listing;

  insert into sessions (listing_id, type, court_id, start_at, duration_min,
                        payment_state, status, completed_at)
  values (v_listing, 'free_hit', current_setting('demo.memorial')::uuid,
          v_start + interval '30 minutes', 90, 'not_required', 'completed',
          v_start + interval '2 hours')
  returning id into v_session;

  insert into session_participants (session_id, profile_id, role, during)
  values
    (v_session, '11111111-1111-1111-1111-111111111111', 'owner',
     tstzrange(v_start + interval '30 minutes', v_start + interval '2 hours', '[)')),
    (v_session, '22222222-2222-2222-2222-222222222222', 'requester',
     tstzrange(v_start + interval '30 minutes', v_start + interval '2 hours', '[)'));
end $$;

\echo 'Demo state ready: 2 active listings, 1 pending request, 1 completed session.'
