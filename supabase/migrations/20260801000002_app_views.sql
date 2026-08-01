-- ============================================================
-- App-facing view additions.
-- PostGIS geography serializes as WKB hex over PostgREST, so the
-- app reads plain lat/lng doubles. Also: court markers need their
-- active listing count, and My Hits needs a requests view that
-- works from both sides of a negotiation.
-- ============================================================

set search_path = public, extensions;

-- listings_map + display_lat/display_lng (same body, columns appended)
create or replace view public.listings_map with (security_invoker = true) as
select m.*,
       st_y(m.display_point::geometry) as display_lat,
       st_x(m.display_point::geometry) as display_lng
from (
  select
    l.id, l.owner_id,
    p.display_name as owner_name, p.avatar_url as owner_avatar, p.ntrp as owner_ntrp,
    l.type, l.window_start, l.window_end, l.duration_min,
    l.location_mode, l.court_id, c.name as court_name,
    l.area_radius_m, l.level_min, l.level_max, l.price_cents, l.description,
    coalesce(
      c.location,
      (select st_centroid(st_collect(cc.location::geometry))::geography
         from listing_courts lc join courts cc on cc.id = lc.court_id
         where lc.listing_id = l.id),
      l.area_public_point
    ) as display_point
  from listings l
  join profiles p on p.id = l.owner_id
  left join courts c on c.id = l.court_id
  where l.status = 'active' and l.window_end > now()
) m;

-- Courts for the map + detail sheet: coordinates and live listing count.
create view public.courts_view with (security_invoker = true) as
select
  c.id, c.name, c.address, c.access, c.indoor, c.surface,
  c.court_count, c.lights, c.notes, c.photo_url, c.tier, c.verification,
  st_y(c.location::geometry) as lat,
  st_x(c.location::geometry) as lng,
  (select count(*)::int
     from listings l
     where l.status = 'active' and l.window_end > now()
       and (l.court_id = c.id
            or exists (select 1 from listing_courts lc
                        where lc.listing_id = l.id and lc.court_id = c.id)))
    as active_listing_count
from courts c;

-- Requests from the caller's perspective: incoming (on my listings)
-- and outgoing (mine on others'). RLS on requests already scopes rows.
create view public.my_requests with (security_invoker = true) as
select
  r.id, r.listing_id, r.status, r.proposed_start, r.message,
  r.last_offer_by, r.created_at,
  l.type as listing_type, l.duration_min, l.price_cents,
  l.window_start, l.window_end,
  case when l.owner_id = auth.uid() then 'incoming' else 'outgoing' end as direction,
  case when l.owner_id = auth.uid() then r.requester_id else l.owner_id end as other_id,
  op.display_name as other_name, op.ntrp as other_ntrp, op.avatar_url as other_avatar,
  r.proposed_court_id, pc.name as proposed_court_name
from requests r
join listings l on l.id = r.listing_id
join profiles op
  on op.id = case when l.owner_id = auth.uid() then r.requester_id else l.owner_id end
left join courts pc on pc.id = r.proposed_court_id;

grant select on public.courts_view, public.my_requests to authenticated;
