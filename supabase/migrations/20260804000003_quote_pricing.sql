-- Quote-mode pricing: paid listing types may now publish without a price.
-- "Let providers quote" (service requests) and "Discuss after request"
-- (provider listings) both encode as price_cents = null. Free hits keep
-- their no-price rule; clients must render null price on paid types as
-- "Quote", never "Free".

-- Drop the table check that forced a price on active paid listings.
-- It was declared inline (auto-named), so find it by definition.
do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
    where conrelid = 'public.listings'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%price_cents is not null%'
  loop
    execute format('alter table public.listings drop constraint %I', c.conname);
  end loop;
end $$;

-- Recreate create_listing without the price_required raise.
create or replace function public.create_listing(
  p_type          listing_type,
  p_window_start  timestamptz,
  p_window_end    timestamptz,
  p_duration_min  int,
  p_location_mode location_mode,
  p_court_id      uuid    default null,
  p_court_ids     uuid[]  default null,
  p_area_lng      float8  default null,
  p_area_lat      float8  default null,
  p_area_radius_m int     default null,
  p_level_min     numeric default null,
  p_level_max     numeric default null,
  p_price_cents   int     default null,
  p_description   text    default null,
  p_publish       boolean default true
) returns uuid
language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_owner  uuid := auth.uid();
  v_exact  extensions.geography;
  v_public extensions.geography;
  v_id     uuid;
begin
  if v_owner is null then raise exception 'not_authenticated'; end if;

  if p_type = 'free_hit' and p_price_cents is not null then
    raise exception 'free_hits_cannot_have_price';
  end if;
  if p_publish and p_window_end <= now() then
    raise exception 'window_in_past';
  end if;

  if p_location_mode = 'fixed_court' then
    if p_court_id is null then raise exception 'court_required'; end if;
    if not exists (select 1 from courts where id = p_court_id) then
      raise exception 'court_not_found';
    end if;

  elsif p_location_mode = 'court_options' then
    if p_court_ids is null or array_length(p_court_ids, 1) < 2 then
      raise exception 'need_at_least_two_courts';
    end if;
    if (select count(*) from courts where id = any (p_court_ids))
       <> (select count(distinct c) from unnest(p_court_ids) c) then
      raise exception 'court_not_found';
    end if;

  else -- flexible_area
    if p_area_lng is null or p_area_lat is null or p_area_radius_m is null then
      raise exception 'area_required';
    end if;
    v_exact  := st_setsrid(st_makepoint(p_area_lng, p_area_lat), 4326)::extensions.geography;
    v_public := public.fuzz_point(v_exact);
  end if;

  insert into listings (
    owner_id, type, status, window_start, window_end, duration_min,
    location_mode, court_id, area_public_point, area_radius_m,
    level_min, level_max, price_cents, description, published_at
  ) values (
    v_owner, p_type,
    case when p_publish then 'active' else 'draft' end::listing_status,
    p_window_start, p_window_end, p_duration_min,
    p_location_mode,
    case when p_location_mode = 'fixed_court' then p_court_id end,
    v_public, p_area_radius_m,
    p_level_min, p_level_max, p_price_cents, p_description,
    case when p_publish then now() end
  ) returning id into v_id;

  if p_location_mode = 'court_options' then
    insert into listing_courts (listing_id, court_id)
    select v_id, distinct_court from (select distinct unnest(p_court_ids) as distinct_court) t;
  end if;

  if p_location_mode = 'flexible_area' then
    insert into listing_private (listing_id, area_exact_point) values (v_id, v_exact);
  end if;

  return v_id;
end
$$;
