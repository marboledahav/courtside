-- ============================================================
-- Production court seed — launch neighborhood only.
--
-- Courts ONLY. No users, no listings: production starts empty of
-- people. Run against the hosted project after `supabase db push`:
--
--   psql "$SUPABASE_DB_URL" -f scripts/seed_courts_prod.sql
--
-- Idempotent via the (source, source_ref) unique index — re-running
-- updates the same rows instead of duplicating them.
--
-- DATA HONESTY: these are real public facilities, but coordinates are
-- approximate (dropped from map reading, not surveyed) and the
-- enrichment fields are partial. Everything is therefore tier
-- 'imported' + verification 'unverified'. Walk the list, fix the pins,
-- and promote a row to 'curated'/'verified' only once a human has
-- actually confirmed it. The OSM import will re-sync on source_ref.
-- ============================================================

set search_path = public, extensions;

insert into public.courts
  (name, address, location, access, indoor, surface, court_count, lights,
   tier, verification, source, source_ref)
values
  -- ---------- Santa Monica ----------
  ('Reed Park Tennis Courts', '1133 7th St, Santa Monica, CA 90403',
   st_setsrid(st_makepoint(-118.4936, 34.0225), 4326)::geography,
   'public', false, 'hard', 6, true, 'imported', 'unverified', 'seed', 'sm-reed-park'),

  ('Memorial Park Tennis Courts', '1401 Olympic Blvd, Santa Monica, CA 90404',
   st_setsrid(st_makepoint(-118.4700, 34.0195), 4326)::geography,
   'public', false, 'hard', 4, true, 'imported', 'unverified', 'seed', 'sm-memorial-park'),

  ('Douglas Park Tennis Courts', '2439 Wilshire Blvd, Santa Monica, CA 90403',
   st_setsrid(st_makepoint(-118.4726, 34.0397), 4326)::geography,
   'public', false, 'hard', 4, false, 'imported', 'unverified', 'seed', 'sm-douglas-park'),

  ('Marine Park Tennis Courts', '1406 Marine St, Santa Monica, CA 90405',
   st_setsrid(st_makepoint(-118.4525, 33.9986), 4326)::geography,
   'public', false, 'hard', 4, true, 'imported', 'unverified', 'seed', 'sm-marine-park'),

  ('Ocean View Park Tennis Courts', '2701 Barnard Way, Santa Monica, CA 90405',
   st_setsrid(st_makepoint(-118.4885, 34.0000), 4326)::geography,
   'public', false, 'hard', 3, false, 'imported', 'unverified', 'seed', 'sm-ocean-view-park'),

  -- ---------- Venice / Mar Vista ----------
  ('Penmar Recreation Center', '1341 Lake St, Venice, CA 90291',
   st_setsrid(st_makepoint(-118.4566, 33.9976), 4326)::geography,
   'public', false, 'hard', 2, true, 'imported', 'unverified', 'seed', 'venice-penmar'),

  ('Mar Vista Recreation Center', '11430 Woodbine St, Los Angeles, CA 90066',
   st_setsrid(st_makepoint(-118.4290, 34.0016), 4326)::geography,
   'public', false, 'hard', 6, true, 'imported', 'unverified', 'seed', 'marvista-rec'),

  ('Westminster Dog Park Courts', '1234 Pacific Ave, Venice, CA 90291',
   st_setsrid(st_makepoint(-118.4780, 33.9880), 4326)::geography,
   'public', false, 'hard', 2, false, 'imported', 'unverified', 'seed', 'venice-westminster'),

  -- ---------- West LA / Brentwood ----------
  ('Stoner Park Tennis Courts', '1835 Stoner Ave, Los Angeles, CA 90025',
   st_setsrid(st_makepoint(-118.4560, 34.0398), 4326)::geography,
   'public', false, 'hard', 4, true, 'imported', 'unverified', 'seed', 'westla-stoner-park'),

  ('Barrington Recreation Center', '333 S Barrington Ave, Los Angeles, CA 90049',
   st_setsrid(st_makepoint(-118.4760, 34.0530), 4326)::geography,
   'public', false, 'hard', 2, true, 'imported', 'unverified', 'seed', 'brentwood-barrington'),

  ('Rancho Park Tennis Center', '2551 Motor Ave, Los Angeles, CA 90064',
   st_setsrid(st_makepoint(-118.4110, 34.0400), 4326)::geography,
   'public', false, 'hard', 16, true, 'imported', 'unverified', 'seed', 'westla-rancho-park'),

  ('Cheviot Hills Recreation Center', '2551 Motor Ave, Los Angeles, CA 90064',
   st_setsrid(st_makepoint(-118.4118, 34.0392), 4326)::geography,
   'public', false, 'hard', 14, true, 'imported', 'unverified', 'seed', 'westla-cheviot-hills'),

  -- ---------- Pacific Palisades ----------
  ('Palisades Recreation Center', '851 Alma Real Dr, Pacific Palisades, CA 90272',
   st_setsrid(st_makepoint(-118.5250, 34.0450), 4326)::geography,
   'public', false, 'hard', 4, true, 'imported', 'unverified', 'seed', 'palisades-rec')

on conflict (source, source_ref) where source_ref is not null
do update set
  name        = excluded.name,
  address     = excluded.address,
  location    = excluded.location,
  access      = excluded.access,
  indoor      = excluded.indoor,
  surface     = excluded.surface,
  court_count = excluded.court_count,
  lights      = excluded.lights,
  updated_at  = now()
-- Never downgrade a court a human has already curated/verified.
where public.courts.tier <> 'curated'
  and public.courts.verification <> 'verified';

select count(*) || ' courts in the directory' as result from public.courts;
