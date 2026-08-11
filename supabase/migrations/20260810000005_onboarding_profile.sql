-- Onboarding fields on profiles.
--
-- The playing area is a ZIP-code centroid plus a travel radius — coarse
-- by construction, chosen by the user, and safe to show publicly. It is
-- NEVER a device location: even the "use my location" path resolves to a
-- ZIP first and stores that ZIP's centroid. Exact coordinates stay in
-- profiles_private (unused by onboarding).

alter table public.profiles
  add column postal_code         text check (postal_code ~ '^[0-9]{5}$'),
  -- centroid of postal_code, the center of the public playing circle
  add column area_center_lat     double precision check (area_center_lat between -90 and 90),
  add column area_center_lng     double precision check (area_center_lng between -180 and 180),
  -- rating system the player identifies with; ntrp stays the matching
  -- currency (clients mirror rating_value into ntrp for usta players)
  add column rating_system       text check (rating_system in ('usta', 'utr')),
  add column rating_value        numeric(3,1) check (rating_value between 1.0 and 16.5),
  add column rating_unknown      boolean not null default false,
  -- product preference, not the OS permission (that lives on-device)
  add column notify_matches      boolean not null default false,
  add column onboarding_complete boolean not null default false;

-- Anyone who already set up a playing area predates onboarding; don't
-- send them through it.
update public.profiles set onboarding_complete = true
  where home_area_label is not null;
