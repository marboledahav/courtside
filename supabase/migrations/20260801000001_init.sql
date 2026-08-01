-- ============================================================
-- Courtside — initial schema
-- Tennis marketplace MVP: profiles, courts, listings, requests,
-- sessions, connections. See docs/product-spec.md.
--
-- Conventions:
--   * Client writes go through security-definer RPCs, never raw inserts.
--   * RLS policies are read guards (+ profile self-update).
--   * Exact coordinates live only in *_private tables.
-- ============================================================

set search_path = public, extensions;

-- ---------- extensions ----------
create extension if not exists postgis    with schema extensions;
create extension if not exists btree_gist with schema extensions;
create extension if not exists moddatetime with schema extensions;
create extension if not exists pgcrypto   with schema extensions;

-- ---------- enums ----------
create type listing_type   as enum ('free_hit', 'paid_hit', 'lesson');
create type listing_status as enum ('draft', 'active', 'booked', 'closed', 'expired');
create type location_mode  as enum ('fixed_court', 'court_options', 'flexible_area');
create type request_status as enum ('pending', 'accepted', 'declined', 'withdrawn', 'expired');
create type party_role     as enum ('requester', 'owner');
create type session_status as enum ('confirmed', 'completed', 'cancelled', 'no_show');
create type payment_state  as enum ('not_required', 'pending', 'authorized', 'paid', 'refunded', 'failed');
create type court_access   as enum ('public', 'private', 'restricted');
create type court_surface  as enum ('hard', 'clay', 'grass', 'carpet', 'other');
create type data_tier      as enum ('imported', 'community', 'curated');
create type verify_status  as enum ('unverified', 'verified', 'flagged');

-- ---------- location privacy ----------
-- Snap a point to a ~500 m grid. Stable per input (no per-read jitter,
-- which would allow averaging attacks). Used for all public map points.
create or replace function public.fuzz_point(p extensions.geography)
returns extensions.geography
language sql immutable
as $$
  select extensions.st_snaptogrid(p::extensions.geometry, 0.005)::extensions.geography
$$;

-- ---------- profiles ----------
create table public.profiles (
  id                    uuid primary key references auth.users (id) on delete cascade,
  display_name          text not null,
  avatar_url            text,
  ntrp                  numeric(2,1) check (ntrp between 1.0 and 7.0),
  bio                   text,
  home_area_label       text,                          -- "Santa Monica" — public, coarse
  travel_radius_m       int  not null default 8000 check (travel_radius_m between 500 and 100000),
  looking_for_free_hits boolean not null default true,
  offers_free_hits      boolean not null default true,
  offers_paid_hits      boolean not null default false,
  offers_lessons        boolean not null default false,
  paid_hit_rate_cents   int check (paid_hit_rate_cents > 0),
  lesson_rate_cents     int check (lesson_rate_cents > 0),
  provider_approved     boolean not null default false, -- gate for paid types at public launch
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);

-- Exact home location: readable only by the owner, never joined into public views.
create table public.profiles_private (
  profile_id uuid primary key references public.profiles (id) on delete cascade,
  home_point extensions.geography(point, 4326),
  created_at timestamptz not null default now()
);

-- Auto-create profile rows on signup.
create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  insert into public.profiles (id, display_name, avatar_url)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'display_name', split_part(new.email, '@', 1), 'Player'),
    new.raw_user_meta_data ->> 'avatar_url'
  );
  insert into public.profiles_private (profile_id) values (new.id);
  return new;
end
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------- courts ----------
create table public.courts (
  id           uuid primary key default gen_random_uuid(),
  name         text not null,
  address      text,
  location     extensions.geography(point, 4326) not null,
  -- enrichment: null = unknown; presence drives UI richness, never blocks listings
  access       court_access,
  indoor       boolean,
  surface      court_surface,
  court_count  int check (court_count between 1 and 60),
  lights       boolean,
  hours        jsonb,
  notes        text,
  photo_url    text,
  tier         data_tier not null default 'imported',
  verification verify_status not null default 'unverified',
  source       text,        -- 'osm' | 'seed' | 'manual' | 'user_submitted'
  source_ref   text,        -- e.g. OSM id, for re-sync without clobbering curated fields
  created_by   uuid references public.profiles (id),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create unique index courts_source_ref_key on public.courts (source, source_ref)
  where source_ref is not null;
create index courts_location_gix on public.courts using gist (location);

-- ---------- listings ----------
create table public.listings (
  id                uuid primary key default gen_random_uuid(),
  owner_id          uuid not null references public.profiles (id) on delete cascade,
  type              listing_type   not null,
  status            listing_status not null default 'draft',
  window_start      timestamptz not null,
  window_end        timestamptz not null,
  duration_min      int not null check (duration_min between 30 and 480),
  location_mode     location_mode not null,
  court_id          uuid references public.courts (id),          -- fixed_court mode
  area_public_point extensions.geography(point, 4326),           -- flexible_area: grid-snapped, safe to show
  area_radius_m     int check (area_radius_m between 500 and 50000),
  level_min         numeric(2,1) check (level_min between 1.0 and 7.0),
  level_max         numeric(2,1) check (level_max between 1.0 and 7.0),
  price_cents       int check (price_cents > 0),
  description       text check (char_length(description) <= 1000),
  published_at      timestamptz,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  check (window_end > window_start),
  check (window_end - window_start >= make_interval(mins => duration_min)),
  check (level_min is null or level_max is null or level_max >= level_min),
  check (location_mode <> 'fixed_court'   or court_id is not null),
  check (location_mode <> 'flexible_area' or (area_public_point is not null and area_radius_m is not null)),
  -- free hits are free; paid types must carry a price to go active
  check (type <> 'free_hit' or price_cents is null),
  check (type =  'free_hit' or status <> 'active' or price_cents is not null)
);

create index listings_active_ix on public.listings (status, window_end);
create index listings_owner_ix  on public.listings (owner_id);

-- Exact chosen point for flexible-area listings. Owner-only.
create table public.listing_private (
  listing_id       uuid primary key references public.listings (id) on delete cascade,
  area_exact_point extensions.geography(point, 4326) not null
);

-- Acceptable courts for court_options mode.
create table public.listing_courts (
  listing_id uuid not null references public.listings (id) on delete cascade,
  court_id   uuid not null references public.courts (id),
  primary key (listing_id, court_id)
);

-- ---------- requests ----------
create table public.requests (
  id                uuid primary key default gen_random_uuid(),
  listing_id        uuid not null references public.listings (id) on delete cascade,
  requester_id      uuid not null references public.profiles (id) on delete cascade,
  status            request_status not null default 'pending',
  proposed_start    timestamptz not null,
  proposed_court_id uuid references public.courts (id),
  message           text check (char_length(message) <= 500),
  -- Structured negotiation: whoever did NOT make the last offer may accept.
  last_offer_by     party_role not null default 'requester',
  responded_at      timestamptz,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);

create unique index requests_one_pending_ix on public.requests (listing_id, requester_id)
  where status = 'pending';
create index requests_listing_ix   on public.requests (listing_id);
create index requests_requester_ix on public.requests (requester_id);

-- ---------- sessions ----------
create table public.sessions (
  id            uuid primary key default gen_random_uuid(),
  listing_id    uuid not null references public.listings (id),
  type          listing_type not null,
  court_id      uuid not null references public.courts (id),  -- exact court agreed before confirm
  start_at      timestamptz not null,
  duration_min  int not null,
  price_cents   int,
  payment_state payment_state  not null default 'not_required',
  status        session_status not null default 'confirmed',
  cancelled_by  uuid references public.profiles (id),
  cancelled_at  timestamptz,
  completed_at  timestamptz,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create index sessions_listing_ix on public.sessions (listing_id);

-- One row per participant. The exclusion constraint makes double-booking
-- impossible at the database level: no profile can hold two overlapping
-- confirmed time ranges, regardless of application races.
create table public.session_participants (
  session_id uuid not null references public.sessions (id) on delete cascade,
  profile_id uuid not null references public.profiles (id) on delete cascade,
  role       party_role not null,
  status     text not null default 'confirmed' check (status in ('confirmed', 'cancelled')),
  during     tstzrange not null,
  primary key (session_id, profile_id),
  constraint no_double_booking
    exclude using gist (profile_id with =, during with &&)
    where (status = 'confirmed')
);

create index participants_profile_ix on public.session_participants (profile_id);

-- ---------- updated_at triggers ----------
create trigger set_updated_at before update on public.profiles
  for each row execute function extensions.moddatetime('updated_at');
create trigger set_updated_at before update on public.courts
  for each row execute function extensions.moddatetime('updated_at');
create trigger set_updated_at before update on public.listings
  for each row execute function extensions.moddatetime('updated_at');
create trigger set_updated_at before update on public.requests
  for each row execute function extensions.moddatetime('updated_at');
create trigger set_updated_at before update on public.sessions
  for each row execute function extensions.moddatetime('updated_at');

-- ---------- RLS helpers ----------
-- security definer to avoid recursive RLS between sessions <-> participants
create or replace function public.is_session_participant(p_session uuid, p_profile uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from session_participants
    where session_id = p_session and profile_id = p_profile
  )
$$;

-- ---------- RLS ----------
alter table public.profiles             enable row level security;
alter table public.profiles_private     enable row level security;
alter table public.courts               enable row level security;
alter table public.listings             enable row level security;
alter table public.listing_private      enable row level security;
alter table public.listing_courts       enable row level security;
alter table public.requests             enable row level security;
alter table public.sessions             enable row level security;
alter table public.session_participants enable row level security;

-- profiles: everyone signed in can read (names on listings); only self can update
create policy profiles_read on public.profiles
  for select to authenticated using (true);
create policy profiles_update_own on public.profiles
  for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- private location data: owner only
create policy profiles_private_own on public.profiles_private
  for all to authenticated using (profile_id = auth.uid()) with check (profile_id = auth.uid());
create policy listing_private_owner_read on public.listing_private
  for select to authenticated using (
    exists (select 1 from listings l where l.id = listing_id and l.owner_id = auth.uid())
  );

-- courts: public directory
create policy courts_read on public.courts
  for select to authenticated using (true);
create policy listing_courts_read on public.listing_courts
  for select to authenticated using (true);

-- listings: owners see all their own; others see only active
create policy listings_read on public.listings
  for select to authenticated using (owner_id = auth.uid() or status = 'active');

-- requests: visible to requester and listing owner only
create policy requests_read on public.requests
  for select to authenticated using (
    requester_id = auth.uid()
    or exists (select 1 from listings l where l.id = listing_id and l.owner_id = auth.uid())
  );

-- sessions: participants only
create policy sessions_read on public.sessions
  for select to authenticated using (public.is_session_participant(id, auth.uid()));
create policy participants_read on public.session_participants
  for select to authenticated using (public.is_session_participant(session_id, auth.uid()));

-- ---------- views (all security_invoker: RLS of the caller applies) ----------

-- The Explore map. Active listings only, with a safe display point:
-- fixed court -> court location; court options -> centroid; flexible -> snapped point.
create view public.listings_map with (security_invoker = true) as
select
  l.id, l.owner_id,
  p.display_name as owner_name, p.avatar_url as owner_avatar, p.ntrp as owner_ntrp,
  l.type, l.window_start, l.window_end, l.duration_min,
  l.location_mode, l.court_id, c.name as court_name,
  l.area_radius_m, l.level_min, l.level_max, l.price_cents, l.description,
  coalesce(
    c.location,
    (select extensions.st_centroid(extensions.st_collect(cc.location::extensions.geometry))::extensions.geography
       from listing_courts lc join courts cc on cc.id = lc.court_id
       where lc.listing_id = l.id),
    l.area_public_point
  ) as display_point
from listings l
join profiles p on p.id = l.owner_id
left join courts c on c.id = l.court_id
where l.status = 'active' and l.window_end > now();

-- My Hits: every session the caller participates in, with the counterparty.
create view public.my_hits with (security_invoker = true) as
select
  s.id, s.listing_id, s.type, s.status, s.payment_state,
  s.start_at, s.duration_min, s.price_cents,
  s.court_id, c.name as court_name,
  me.role as my_role,
  oth.profile_id as other_id, op.display_name as other_name, op.avatar_url as other_avatar
from sessions s
join session_participants me  on me.session_id = s.id and me.profile_id = auth.uid()
join session_participants oth on oth.session_id = s.id and oth.profile_id <> auth.uid()
join profiles op on op.id = oth.profile_id
join courts c on c.id = s.court_id;

-- Connections: people the caller has completed sessions with. Derived, no write path.
create view public.connections with (security_invoker = true) as
select
  oth.profile_id as other_id,
  op.display_name, op.avatar_url, op.ntrp,
  array_agg(distinct s.type) as session_types,
  max(s.start_at) as last_session_at,
  count(*)::int as completed_sessions
from sessions s
join session_participants me  on me.session_id = s.id and me.profile_id = auth.uid()
join session_participants oth on oth.session_id = s.id and oth.profile_id <> auth.uid()
join profiles op on op.id = oth.profile_id
where s.status = 'completed'
group by oth.profile_id, op.display_name, op.avatar_url, op.ntrp;

-- ============================================================
-- RPCs — the only write path for clients
-- ============================================================

-- Shared validation for request proposals (create + counter).
-- Returns the resolved court id.
create or replace function public.validate_proposal(
  p_listing public.listings,
  p_start   timestamptz,
  p_court   uuid
) returns uuid
language plpgsql stable security definer set search_path = public, extensions
as $$
declare
  v_loc extensions.geography;
begin
  if p_start < p_listing.window_start
     or (p_start + make_interval(mins => p_listing.duration_min)) > p_listing.window_end then
    raise exception 'proposed_time_outside_window';
  end if;

  if p_listing.location_mode = 'fixed_court' then
    if p_court is not null and p_court <> p_listing.court_id then
      raise exception 'court_not_allowed';
    end if;
    return p_listing.court_id;

  elsif p_listing.location_mode = 'court_options' then
    if p_court is null then raise exception 'court_required'; end if;
    if not exists (select 1 from listing_courts
                   where listing_id = p_listing.id and court_id = p_court) then
      raise exception 'court_not_allowed';
    end if;
    return p_court;

  else -- flexible_area
    if p_court is null then raise exception 'court_required'; end if;
    select location into v_loc from courts where id = p_court;
    if v_loc is null then raise exception 'court_not_found'; end if;
    -- +1km slop absorbs the public-point grid snapping
    if not st_dwithin(v_loc, p_listing.area_public_point, p_listing.area_radius_m + 1000) then
      raise exception 'court_outside_area';
    end if;
    return p_court;
  end if;
end
$$;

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
  if p_type <> 'free_hit' and p_price_cents is null then
    raise exception 'price_required';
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

create or replace function public.publish_listing(p_listing_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  lst listings%rowtype;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  select * into lst from listings where id = p_listing_id for update;
  if not found or lst.owner_id <> auth.uid() then raise exception 'not_authorized'; end if;
  if lst.status <> 'draft' then raise exception 'listing_not_draft'; end if;
  if lst.window_end <= now() then raise exception 'window_in_past'; end if;
  update listings set status = 'active', published_at = now() where id = p_listing_id;
end
$$;

create or replace function public.close_listing(p_listing_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  lst listings%rowtype;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  select * into lst from listings where id = p_listing_id for update;
  if not found or lst.owner_id <> auth.uid() then raise exception 'not_authorized'; end if;
  if lst.status not in ('draft', 'active') then raise exception 'listing_not_open'; end if;
  update listings set status = 'closed' where id = p_listing_id;
  update requests set status = 'expired'
    where listing_id = p_listing_id and status = 'pending';
end
$$;

create or replace function public.create_request(
  p_listing_id     uuid,
  p_proposed_start timestamptz,
  p_court_id       uuid default null,
  p_message        text default null
) returns uuid
language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_requester uuid := auth.uid();
  lst         listings%rowtype;
  v_court     uuid;
  v_id        uuid;
begin
  if v_requester is null then raise exception 'not_authenticated'; end if;

  select * into lst from listings where id = p_listing_id;
  if not found then raise exception 'listing_not_found'; end if;
  if lst.owner_id = v_requester then raise exception 'cannot_request_own_listing'; end if;
  if lst.status <> 'active' or lst.window_end <= now() then
    raise exception 'listing_not_active';
  end if;

  v_court := public.validate_proposal(lst, p_proposed_start, p_court_id);

  begin
    insert into requests (listing_id, requester_id, proposed_start, proposed_court_id, message)
    values (p_listing_id, v_requester, p_proposed_start, v_court, p_message)
    returning id into v_id;
  exception when unique_violation then
    raise exception 'request_already_pending';
  end;

  return v_id;
end
$$;

-- Structured negotiation: either party proposes a new time/court; the offer
-- flips to them and the other party may accept. This replaces free-form chat.
create or replace function public.counter_request(
  p_request_id     uuid,
  p_proposed_start timestamptz,
  p_court_id       uuid default null
) returns void
language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_caller uuid := auth.uid();
  req      requests%rowtype;
  lst      listings%rowtype;
  v_court  uuid;
begin
  if v_caller is null then raise exception 'not_authenticated'; end if;

  select * into req from requests where id = p_request_id for update;
  if not found then raise exception 'request_not_found'; end if;
  if req.status <> 'pending' then raise exception 'request_not_pending'; end if;

  select * into lst from listings where id = req.listing_id;
  if v_caller <> lst.owner_id and v_caller <> req.requester_id then
    raise exception 'not_authorized';
  end if;

  v_court := public.validate_proposal(lst, p_proposed_start, p_court_id);

  update requests set
    proposed_start    = p_proposed_start,
    proposed_court_id = v_court,
    last_offer_by     = case when v_caller = lst.owner_id then 'owner' else 'requester' end::party_role
  where id = p_request_id;
end
$$;

create or replace function public.withdraw_request(p_request_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  req requests%rowtype;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  select * into req from requests where id = p_request_id for update;
  if not found or req.requester_id <> auth.uid() then raise exception 'not_authorized'; end if;
  if req.status <> 'pending' then raise exception 'request_not_pending'; end if;
  update requests set status = 'withdrawn', responded_at = now() where id = p_request_id;
end
$$;

create or replace function public.decline_request(p_request_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  req requests%rowtype;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  select * into req from requests where id = p_request_id for update;
  if not found then raise exception 'request_not_found'; end if;
  if not exists (select 1 from listings l
                 where l.id = req.listing_id and l.owner_id = auth.uid()) then
    raise exception 'not_authorized';
  end if;
  if req.status <> 'pending' then raise exception 'request_not_pending'; end if;
  update requests set status = 'declined', responded_at = now() where id = p_request_id;
end
$$;

-- The transactional core of the product. Accepting a request:
--   creates the session + participants (exclusion constraint guards overlaps),
--   books the listing, expires all sibling pending requests.
-- All or nothing.
create or replace function public.accept_request(p_request_id uuid)
returns uuid
language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_caller  uuid := auth.uid();
  req       requests%rowtype;
  lst       listings%rowtype;
  v_court   uuid;
  v_during  tstzrange;
  v_session uuid;
begin
  if v_caller is null then raise exception 'not_authenticated'; end if;

  select * into req from requests where id = p_request_id for update;
  if not found then raise exception 'request_not_found'; end if;

  select * into lst from listings where id = req.listing_id for update;

  -- whoever did NOT make the last offer may accept
  if req.last_offer_by = 'requester' then
    if v_caller <> lst.owner_id then raise exception 'not_authorized'; end if;
  else
    if v_caller <> req.requester_id then raise exception 'not_authorized'; end if;
  end if;

  if req.status <> 'pending' then raise exception 'request_not_pending'; end if;
  if lst.status <> 'active' or lst.window_end <= now() then
    raise exception 'listing_not_active';
  end if;

  v_court := coalesce(req.proposed_court_id, lst.court_id);
  if v_court is null then raise exception 'court_required'; end if;

  v_during := tstzrange(
    req.proposed_start,
    req.proposed_start + make_interval(mins => lst.duration_min),
    '[)'
  );

  insert into sessions (listing_id, type, court_id, start_at, duration_min,
                        price_cents, payment_state)
  values (lst.id, lst.type, v_court, req.proposed_start, lst.duration_min,
          lst.price_cents,
          case when lst.type = 'free_hit' then 'not_required' else 'pending' end::payment_state)
  returning id into v_session;

  begin
    insert into session_participants (session_id, profile_id, role, during)
    values (v_session, lst.owner_id,    'owner',     v_during),
           (v_session, req.requester_id, 'requester', v_during);
  exception when exclusion_violation then
    raise exception 'schedule_conflict';
  end;

  update requests set status = 'accepted', responded_at = now() where id = req.id;
  update listings set status = 'booked' where id = lst.id;
  update requests set status = 'expired', responded_at = now()
    where listing_id = lst.id and status = 'pending' and id <> req.id;

  return v_session;
end
$$;

create or replace function public.cancel_session(p_session_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_caller uuid := auth.uid();
begin
  if v_caller is null then raise exception 'not_authenticated'; end if;
  if not public.is_session_participant(p_session_id, v_caller) then
    raise exception 'not_authorized';
  end if;
  if not exists (select 1 from sessions
                 where id = p_session_id and status = 'confirmed') then
    raise exception 'session_not_confirmed';
  end if;
  update sessions
     set status = 'cancelled', cancelled_by = v_caller, cancelled_at = now()
   where id = p_session_id;
  -- release the participants' time ranges from the exclusion constraint
  update session_participants set status = 'cancelled' where session_id = p_session_id;
end
$$;

create or replace function public.complete_session(p_session_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_caller uuid := auth.uid();
  s        sessions%rowtype;
begin
  if v_caller is null then raise exception 'not_authenticated'; end if;
  if not public.is_session_participant(p_session_id, v_caller) then
    raise exception 'not_authorized';
  end if;
  select * into s from sessions where id = p_session_id for update;
  if s.status <> 'confirmed' then raise exception 'session_not_confirmed'; end if;
  if s.start_at > now() then raise exception 'session_not_started'; end if;
  update sessions set status = 'completed', completed_at = now() where id = p_session_id;
end
$$;

-- ---------- housekeeping ----------
-- Runs from pg_cron; safe to call any time. The map query filters on
-- window_end regardless, so a delayed run never leaves stale pins visible.
create or replace function public.expire_stale()
returns void
language plpgsql security definer set search_path = public
as $$
begin
  update listings set status = 'expired'
    where status = 'active' and window_end <= now();

  update requests r set status = 'expired', responded_at = now()
    from listings l
    where r.listing_id = l.id
      and r.status = 'pending'
      and l.status in ('expired', 'closed', 'booked');

  -- auto-complete sessions nobody marked, half a day after they ended
  update sessions set status = 'completed', completed_at = now()
    where status = 'confirmed'
      and start_at + make_interval(mins => duration_min) < now() - interval '12 hours';
end
$$;

-- ---------- grants ----------
-- Explicit privilege posture (RLS further restricts rows):
--   * authenticated: read tables/views, execute RPCs. No direct DML —
--     writes go through security-definer functions.
--   * profiles / profiles_private: the two self-service exceptions.
--   * anon: nothing. The app requires sign-in.
grant usage on schema public to authenticated, service_role;

grant select on all tables in schema public to authenticated;
grant update on public.profiles to authenticated;
grant insert, update, delete on public.profiles_private to authenticated;
grant all on all tables in schema public to service_role;

revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated, service_role;

-- Schedule if pg_cron is available (it is on hosted Supabase and the local stack).
do $$
begin
  create extension if not exists pg_cron;
  perform cron.schedule('expire-stale', '*/10 * * * *', 'select public.expire_stale()');
exception when others then
  raise notice 'pg_cron unavailable, skipping schedule: %', sqlerrm;
end
$$;
