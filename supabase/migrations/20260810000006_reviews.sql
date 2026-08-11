-- ============================================================
-- Reviews & coach profiles.
--
-- Post-session loop: session ends -> participant records what
-- happened (session_outcomes) -> eligible client reviews the
-- provider (reviews) -> provider may respond once
-- (review_responses). Public surfaces are DEFINER views that
-- expose only published rows and only safe columns — private
-- fields (would_book_again, private_tags, private notes, exact
-- session times) are structurally absent from anything a
-- stranger can select.
--
-- Aggregates (coach_review_stats) are plain views over published
-- reviews, so they are consistent by construction — no counters
-- to drift. A review never touches payment_state: payouts are
-- independent of reviews by design.
-- ============================================================

set search_path = public, extensions;

-- ---------- enums ----------
create type review_status as enum
  ('draft', 'submitted', 'pending_moderation', 'published', 'hidden', 'rejected');
create type outcome_kind as enum
  ('completed_as_planned', 'completed_with_changes', 'did_not_happen', 'needs_help');

-- ---------- services ----------
-- What a provider offers, shown as rows on their coach page.
-- Sessions keep referencing listings; a service is the durable
-- description of the offering (name, duration, price framing).
create table public.services (
  id                uuid primary key default gen_random_uuid(),
  owner_id          uuid not null references public.profiles (id) on delete cascade,
  listing_type      listing_type not null check (listing_type <> 'free_hit'),
  name              text not null check (char_length(name) between 1 and 80),
  summary           text check (char_length(summary) <= 140),
  details           text check (char_length(details) <= 1000),
  duration_min      int not null check (duration_min between 30 and 240),
  duration_max_min  int check (duration_max_min >= duration_min),
  price_cents       int check (price_cents > 0),
  price_is_starting boolean not null default false,
  levels_label      text,
  court_fee_policy  text,
  active            boolean not null default true,
  sort_order        int not null default 0,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
create index services_owner_ix on public.services (owner_id, active);

-- ---------- coach page details ----------
-- Provider-page fields that don't belong on the core profile row.
create table public.coach_details (
  profile_id        uuid primary key references public.profiles (id) on delete cascade,
  specialties       text[] not null default '{}',
  beginner_friendly boolean not null default true,
  level_min         numeric(2,1) check (level_min between 1.0 and 7.0),
  level_max         numeric(2,1) check (level_max between 1.0 and 7.0),
  focus             text check (focus in ('recreational', 'competitive', 'both')),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  check (level_min is null or level_max is null or level_max >= level_min)
);

-- ---------- blocks ----------
create table public.user_blocks (
  blocker_id uuid not null references public.profiles (id) on delete cascade,
  blocked_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

-- ---------- session outcomes ----------
-- "What happened?" — operational truth captured before any public
-- review. Never public; support/moderation context only.
create table public.session_outcomes (
  id                uuid primary key default gen_random_uuid(),
  session_id        uuid not null references public.sessions (id) on delete cascade,
  participant_id    uuid not null references public.profiles (id) on delete cascade,
  outcome           outcome_kind not null,
  structured_reason text,
  private_note      text check (char_length(private_note) <= 1000),
  submitted_at      timestamptz not null default now(),
  unique (session_id, participant_id)
);

-- ---------- reviews ----------
create table public.reviews (
  id                uuid primary key default gen_random_uuid(),
  session_id        uuid not null references public.sessions (id) on delete cascade,
  reviewer_id       uuid not null references public.profiles (id) on delete cascade,
  reviewee_id       uuid not null references public.profiles (id) on delete cascade,
  service_id        uuid references public.services (id) on delete set null,
  service_type      listing_type not null,
  rating            int not null check (rating between 1 and 5),
  public_tags       text[] not null default '{}' check (coalesce(array_length(public_tags, 1), 0) <= 4),
  private_tags      text[] not null default '{}' check (coalesce(array_length(private_tags, 1), 0) <= 6),
  written_review    text check (char_length(written_review) <= 500),
  -- Private product signal; never exposed publicly.
  would_book_again  text not null check (would_book_again in ('yes', 'maybe', 'no')),
  status            review_status not null default 'submitted',
  submitted_at      timestamptz not null default now(),
  published_at      timestamptz,
  editable_until    timestamptz,
  moderation_reason text,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  unique (session_id, reviewer_id, reviewee_id),
  check (reviewer_id <> reviewee_id)
);
create index reviews_reviewee_ix on public.reviews (reviewee_id, status);

-- ---------- coach responses ----------
create table public.review_responses (
  id             uuid primary key default gen_random_uuid(),
  review_id      uuid not null unique references public.reviews (id) on delete cascade,
  author_id      uuid not null references public.profiles (id) on delete cascade,
  body           text not null check (char_length(body) between 1 and 500),
  status         review_status not null default 'published',
  published_at   timestamptz,
  editable_until timestamptz,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

-- ---------- profile reports ----------
create table public.profile_reports (
  id          uuid primary key default gen_random_uuid(),
  profile_id  uuid not null references public.profiles (id) on delete cascade,
  reporter_id uuid not null references public.profiles (id) on delete cascade,
  reason      text not null,
  note        text check (char_length(note) <= 1000),
  status      text not null default 'open' check (status in ('open', 'reviewed', 'dismissed', 'actioned')),
  created_at  timestamptz not null default now(),
  unique (profile_id, reporter_id)
);

-- ---------- review reports ----------
create table public.review_reports (
  id          uuid primary key default gen_random_uuid(),
  review_id   uuid not null references public.reviews (id) on delete cascade,
  reporter_id uuid not null references public.profiles (id) on delete cascade,
  reason      text not null,
  note        text check (char_length(note) <= 1000),
  status      text not null default 'open' check (status in ('open', 'reviewed', 'dismissed', 'actioned')),
  created_at  timestamptz not null default now(),
  unique (review_id, reporter_id)
);

-- ---------- updated_at triggers ----------
create trigger set_updated_at before update on public.services
  for each row execute function extensions.moddatetime('updated_at');
create trigger set_updated_at before update on public.coach_details
  for each row execute function extensions.moddatetime('updated_at');
create trigger set_updated_at before update on public.reviews
  for each row execute function extensions.moddatetime('updated_at');
create trigger set_updated_at before update on public.review_responses
  for each row execute function extensions.moddatetime('updated_at');

-- ---------- RLS ----------
alter table public.services         enable row level security;
alter table public.coach_details    enable row level security;
alter table public.user_blocks      enable row level security;
alter table public.session_outcomes enable row level security;
alter table public.reviews          enable row level security;
alter table public.review_responses enable row level security;
alter table public.review_reports   enable row level security;
alter table public.profile_reports  enable row level security;

-- services & coach details: public provider info
create policy services_read on public.services
  for select to authenticated using (active or owner_id = auth.uid());
create policy coach_details_read on public.coach_details
  for select to authenticated using (true);

-- blocks / outcomes / reports: only your own rows
create policy blocks_own on public.user_blocks
  for select to authenticated using (blocker_id = auth.uid());
create policy outcomes_own on public.session_outcomes
  for select to authenticated using (participant_id = auth.uid());
create policy reports_own on public.review_reports
  for select to authenticated using (reporter_id = auth.uid());
create policy profile_reports_own on public.profile_reports
  for select to authenticated using (reporter_id = auth.uid());

-- reviews / responses: authors read their own rows in any status
-- (drafts, held-for-moderation). Everyone else reads through the
-- published-only definer views below.
create policy reviews_own on public.reviews
  for select to authenticated using (reviewer_id = auth.uid());
create policy responses_own on public.review_responses
  for select to authenticated using (author_id = auth.uid());

-- ---------- helpers ----------
create or replace function public.is_user_blocked(p_a uuid, p_b uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from user_blocks
    where (blocker_id = p_a and blocked_id = p_b)
       or (blocker_id = p_b and blocked_id = p_a)
  )
$$;

-- Basic pre-publication screen. Returns a moderation reason, or
-- null when nothing obvious was found. Deliberately conservative:
-- it holds content for a human, it never rewrites it.
create or replace function public.review_moderation_reason(p_text text)
returns text
language plpgsql immutable
as $$
begin
  if p_text is null or btrim(p_text) = '' then return null; end if;
  if p_text ~* '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' then
    return 'contact_email_detected';
  end if;
  if p_text ~ '(\(\d{3}\)\s?|\d{3}[\s.-])\d{3}[\s.-]\d{4}' then
    return 'contact_phone_detected';
  end if;
  if p_text ~* '(https?://|www\.)' then
    return 'link_detected';
  end if;
  if p_text ~* '\y(refund|chargeback|lawsuit|sue|lawyer|police)\y' then
    return 'claim_requires_review';
  end if;
  if p_text ~* '\y(kill|hurt you|assault)\y' then
    return 'safety_review';
  end if;
  return null;
end
$$;

-- Shared eligibility logic. Reports one reason at a time, in the
-- order a client wants to hear them.
create or replace function public.review_eligibility(p_session_id uuid)
returns table (
  eligible     boolean,
  reason       text,
  reviewee_id  uuid,
  reviewee_name text,
  service_type listing_type,
  ends_at      timestamptz,
  window_closes_at timestamptz,
  existing_review_id uuid
)
language plpgsql stable security definer set search_path = public
as $$
declare
  v_caller   uuid := auth.uid();
  s          sessions%rowtype;
  v_provider uuid;
  v_my_role  party_role;
  v_end      timestamptz;
  v_existing uuid;
  v_reason   text;
begin
  if v_caller is null then raise exception 'not_authenticated'; end if;

  select * into s from sessions where id = p_session_id;
  if not found or not public.is_session_participant(p_session_id, v_caller) then
    return query select false, 'not_participant'::text, null::uuid, null::text,
      null::listing_type, null::timestamptz, null::timestamptz, null::uuid;
    return;
  end if;

  select sp.role into v_my_role from session_participants sp
    where sp.session_id = p_session_id and sp.profile_id = v_caller;
  select sp.profile_id into v_provider from session_participants sp
    where sp.session_id = p_session_id and sp.role = 'owner';

  v_end := s.start_at + make_interval(mins => s.duration_min);
  select r.id into v_existing from reviews r
    where r.session_id = p_session_id and r.reviewer_id = v_caller;

  if    s.type = 'free_hit'                then v_reason := 'not_provider_session';
  elsif v_my_role = 'owner'                then v_reason := 'reviewer_is_provider';
  elsif s.status = 'cancelled'             then v_reason := 'session_cancelled';
  elsif s.status = 'no_show'               then v_reason := 'session_no_show';
  elsif v_end > now()                      then v_reason := 'session_not_ended';
  elsif exists (select 1 from session_outcomes o
                where o.session_id = p_session_id and o.participant_id = v_caller
                  and o.outcome = 'did_not_happen')
                                           then v_reason := 'marked_not_happened';
  elsif v_existing is not null             then v_reason := 'already_reviewed';
  elsif public.is_user_blocked(v_caller, v_provider)
                                           then v_reason := 'blocked';
  elsif v_end + interval '14 days' < now() then v_reason := 'review_window_closed';
  end if;

  return query select
    (v_reason is null), v_reason, v_provider,
    (select display_name from profiles where id = v_provider),
    s.type, v_end, v_end + interval '14 days', v_existing;
end
$$;

-- ---------- RPCs ----------

create or replace function public.upsert_service(
  p_id               uuid default null,
  p_listing_type     listing_type default 'lesson',
  p_name             text default null,
  p_summary          text default null,
  p_details          text default null,
  p_duration_min     int default 60,
  p_duration_max_min int default null,
  p_price_cents      int default null,
  p_price_is_starting boolean default false,
  p_levels_label     text default null,
  p_court_fee_policy text default null,
  p_active           boolean default true,
  p_sort_order       int default 0
) returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_owner uuid := auth.uid();
  v_id    uuid;
begin
  if v_owner is null then raise exception 'not_authenticated'; end if;
  if p_name is null or btrim(p_name) = '' then raise exception 'service_name_required'; end if;

  if p_id is null then
    insert into services (owner_id, listing_type, name, summary, details,
                          duration_min, duration_max_min, price_cents, price_is_starting,
                          levels_label, court_fee_policy, active, sort_order)
    values (v_owner, p_listing_type, p_name, p_summary, p_details,
            p_duration_min, p_duration_max_min, p_price_cents, p_price_is_starting,
            p_levels_label, p_court_fee_policy, p_active, p_sort_order)
    returning id into v_id;
  else
    update services set
      listing_type = p_listing_type, name = p_name, summary = p_summary,
      details = p_details, duration_min = p_duration_min,
      duration_max_min = p_duration_max_min, price_cents = p_price_cents,
      price_is_starting = p_price_is_starting, levels_label = p_levels_label,
      court_fee_policy = p_court_fee_policy, active = p_active, sort_order = p_sort_order
    where id = p_id and owner_id = v_owner
    returning id into v_id;
    if v_id is null then raise exception 'not_authorized'; end if;
  end if;
  return v_id;
end
$$;

create or replace function public.upsert_coach_details(
  p_specialties       text[] default '{}',
  p_beginner_friendly boolean default true,
  p_level_min         numeric default null,
  p_level_max         numeric default null,
  p_focus             text default null
) returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  insert into coach_details (profile_id, specialties, beginner_friendly, level_min, level_max, focus)
  values (auth.uid(), p_specialties, p_beginner_friendly, p_level_min, p_level_max, p_focus)
  on conflict (profile_id) do update set
    specialties = excluded.specialties,
    beginner_friendly = excluded.beginner_friendly,
    level_min = excluded.level_min,
    level_max = excluded.level_max,
    focus = excluded.focus;
end
$$;

create or replace function public.block_user(p_profile_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if p_profile_id = auth.uid() then raise exception 'cannot_block_self'; end if;
  insert into user_blocks (blocker_id, blocked_id) values (auth.uid(), p_profile_id)
  on conflict do nothing;
end
$$;

create or replace function public.unblock_user(p_profile_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  delete from user_blocks where blocker_id = auth.uid() and blocked_id = p_profile_id;
end
$$;

create or replace function public.submit_session_outcome(
  p_session_id        uuid,
  p_outcome           outcome_kind,
  p_structured_reason text default null,
  p_private_note      text default null
) returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_caller uuid := auth.uid();
  v_id     uuid;
begin
  if v_caller is null then raise exception 'not_authenticated'; end if;
  if not public.is_session_participant(p_session_id, v_caller) then
    raise exception 'not_authorized';
  end if;

  insert into session_outcomes (session_id, participant_id, outcome, structured_reason, private_note)
  values (p_session_id, v_caller, p_outcome, p_structured_reason, p_private_note)
  on conflict (session_id, participant_id) do update set
    outcome = excluded.outcome,
    structured_reason = excluded.structured_reason,
    private_note = excluded.private_note,
    submitted_at = now()
  returning id into v_id;
  return v_id;
end
$$;

-- A no-show is an operational report, not a review. Only after the
-- scheduled start; releases the participants' exclusion ranges the
-- same way cancel does.
create or replace function public.report_no_show(p_session_id uuid)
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
  update sessions set status = 'no_show' where id = p_session_id;
  update session_participants set status = 'cancelled' where session_id = p_session_id;
end
$$;

-- The one write path for public coach reviews. Re-validates
-- everything server-side; the client's eligibility check is a
-- convenience, not a gate.
create or replace function public.submit_review(
  p_session_id       uuid,
  p_rating           int,
  p_public_tags      text[] default '{}',
  p_private_tags     text[] default '{}',
  p_written_review   text default null,
  p_would_book_again text default 'maybe'
) returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_caller  uuid := auth.uid();
  e         record;
  v_reason  text;
  v_status  review_status;
  v_service uuid;
  v_public  text[] := coalesce(p_public_tags, '{}');
  v_private text[] := coalesce(p_private_tags, '{}');
  v_written text := nullif(btrim(coalesce(p_written_review, '')), '');
  v_id      uuid;
  s         sessions%rowtype;
begin
  if v_caller is null then raise exception 'not_authenticated'; end if;
  if p_rating is null or p_rating not between 1 and 5 then
    raise exception 'rating_required';
  end if;
  if p_would_book_again not in ('yes', 'maybe', 'no') then
    raise exception 'invalid_book_again';
  end if;
  if char_length(coalesce(v_written, '')) > 500 then
    raise exception 'review_too_long';
  end if;

  select * into e from public.review_eligibility(p_session_id);
  if not e.eligible then raise exception '%', e.reason; end if;

  -- Ratings of 3 and below never publish tags as badges: everything
  -- the client selected is kept as structured private feedback.
  if p_rating <= 3 then
    v_private := (select array(select distinct t from unnest(v_private || v_public) t));
    v_public  := '{}';
  end if;

  v_reason := public.review_moderation_reason(v_written);
  v_status := case when v_reason is null then 'published' else 'pending_moderation' end;

  select * into s from sessions where id = p_session_id;
  -- Best-effort service link: the provider's active service of the
  -- session's type (single-service providers). Purely descriptive.
  select id into v_service from services
    where owner_id = e.reviewee_id and listing_type = s.type and active
    order by sort_order limit 1;

  begin
    insert into reviews (session_id, reviewer_id, reviewee_id, service_id, service_type,
                         rating, public_tags, private_tags, written_review, would_book_again,
                         status, published_at, editable_until, moderation_reason)
    values (p_session_id, v_caller, e.reviewee_id, v_service, s.type,
            p_rating, v_public, v_private, v_written, p_would_book_again,
            v_status,
            case when v_status = 'published' then now() end,
            now() + interval '24 hours',
            v_reason)
    returning id into v_id;
  exception when unique_violation then
    raise exception 'already_reviewed';
  end;

  return v_id;
end
$$;

create or replace function public.respond_to_review(p_review_id uuid, p_body text)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_caller uuid := auth.uid();
  r        reviews%rowtype;
  v_reason text;
  v_status review_status;
  v_id     uuid;
begin
  if v_caller is null then raise exception 'not_authenticated'; end if;
  if p_body is null or btrim(p_body) = '' then raise exception 'response_required'; end if;
  if char_length(p_body) > 500 then raise exception 'response_too_long'; end if;

  select * into r from reviews where id = p_review_id;
  if not found or r.reviewee_id <> v_caller then raise exception 'not_authorized'; end if;
  if r.status <> 'published' then raise exception 'review_not_published'; end if;

  v_reason := public.review_moderation_reason(p_body);
  v_status := case when v_reason is null then 'published' else 'pending_moderation' end;

  begin
    insert into review_responses (review_id, author_id, body, status, published_at, editable_until)
    values (p_review_id, v_caller, btrim(p_body), v_status,
            case when v_status = 'published' then now() end,
            now() + interval '24 hours')
    returning id into v_id;
  exception when unique_violation then
    raise exception 'already_responded';
  end;
  return v_id;
end
$$;

create or replace function public.update_review_response(p_response_id uuid, p_body text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_caller uuid := auth.uid();
  resp     review_responses%rowtype;
  v_reason text;
begin
  if v_caller is null then raise exception 'not_authenticated'; end if;
  if p_body is null or btrim(p_body) = '' then raise exception 'response_required'; end if;
  if char_length(p_body) > 500 then raise exception 'response_too_long'; end if;

  select * into resp from review_responses where id = p_response_id for update;
  if not found or resp.author_id <> v_caller then raise exception 'not_authorized'; end if;
  if resp.editable_until < now() then raise exception 'edit_window_closed'; end if;

  v_reason := public.review_moderation_reason(p_body);
  update review_responses set
    body = btrim(p_body),
    status = case when v_reason is null then 'published' else 'pending_moderation' end::review_status,
    published_at = case when v_reason is null then coalesce(published_at, now()) end
  where id = p_response_id;
end
$$;

create or replace function public.delete_review_response(p_response_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  delete from review_responses where id = p_response_id and author_id = auth.uid();
  if not found then raise exception 'not_authorized'; end if;
end
$$;

create or replace function public.report_profile(
  p_profile_id uuid,
  p_reason     text,
  p_note       text default null
) returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_caller uuid := auth.uid();
  v_id     uuid;
begin
  if v_caller is null then raise exception 'not_authenticated'; end if;
  if p_reason is null or btrim(p_reason) = '' then raise exception 'reason_required'; end if;
  if p_profile_id = v_caller then raise exception 'cannot_report_self'; end if;

  insert into profile_reports (profile_id, reporter_id, reason, note)
  values (p_profile_id, v_caller, p_reason, p_note)
  on conflict (profile_id, reporter_id) do update set
    reason = excluded.reason, note = excluded.note
  returning id into v_id;
  return v_id;
end
$$;

create or replace function public.report_review(
  p_review_id uuid,
  p_reason    text,
  p_note      text default null
) returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_caller uuid := auth.uid();
  v_id     uuid;
begin
  if v_caller is null then raise exception 'not_authenticated'; end if;
  if p_reason is null or btrim(p_reason) = '' then raise exception 'reason_required'; end if;
  if not exists (select 1 from reviews where id = p_review_id) then
    raise exception 'review_not_found';
  end if;

  begin
    insert into review_reports (review_id, reporter_id, reason, note)
    values (p_review_id, v_caller, p_reason, p_note)
    returning id into v_id;
  exception when unique_violation then
    raise exception 'already_reported';
  end;
  return v_id;
end
$$;

-- ---------- public read surfaces (definer views) ----------
-- These intentionally do NOT set security_invoker: they run as the
-- view owner so they can serve published reviews to everyone while
-- the base tables stay locked to their authors. Each view filters
-- to published rows and selects only publishable columns.

-- Published reviews for a coach page. Month granularity only —
-- never the exact session timestamp.
create view public.coach_reviews_public as
select
  r.id,
  r.reviewee_id as coach_id,
  r.service_type,
  r.service_id,
  sv.name as service_name,
  r.rating,
  r.public_tags,
  r.written_review,
  r.published_at,
  date_trunc('month', s.start_at)::date as session_month,
  case
    when position(' ' in p.display_name) > 0
      then split_part(p.display_name, ' ', 1) || ' ' ||
           left(split_part(p.display_name, ' ', 2), 1) || '.'
    else p.display_name
  end as reviewer_name,
  p.avatar_url as reviewer_avatar,
  rr.id as response_id,
  rr.body as response_body,
  rr.published_at as response_published_at
from reviews r
join profiles p on p.id = r.reviewer_id
join sessions s on s.id = r.session_id
left join services sv on sv.id = r.service_id
left join review_responses rr on rr.review_id = r.id and rr.status = 'published'
where r.status = 'published';

-- Aggregates for the review summary block. Published only, so
-- hidden/rejected rows can never contribute.
create view public.coach_review_stats as
select
  r.reviewee_id as coach_id,
  count(*)::int as review_count,
  round(avg(r.rating)::numeric, 1) as avg_rating,
  count(*) filter (where r.rating = 5)::int as star5,
  count(*) filter (where r.rating = 4)::int as star4,
  count(*) filter (where r.rating = 3)::int as star3,
  count(*) filter (where r.rating = 2)::int as star2,
  count(*) filter (where r.rating = 1)::int as star1,
  (select array_agg(tag order by uses desc, tag)
     from (select t as tag, count(*) as uses
             from reviews r2, unnest(r2.public_tags) t
            where r2.reviewee_id = r.reviewee_id and r2.status = 'published'
            group by t
            order by count(*) desc, t
            limit 4) top_tags) as top_tags
from reviews r
where r.status = 'published'
group by r.reviewee_id;

-- The coach profile header in one read: identity, provider info,
-- verified activity numbers, review aggregates, response time.
-- Typical response time is measured from real request handling
-- (median minutes to a decision or counter), and only reported
-- once five or more requests have been answered.
create view public.coach_profiles as
select
  p.id,
  p.display_name,
  p.avatar_url,
  p.home_area_label,
  p.ntrp,
  p.bio,
  p.offers_paid_hits,
  p.offers_lessons,
  p.paid_hit_rate_cents,
  p.lesson_rate_cents,
  p.created_at as member_since,
  cd.specialties,
  cd.beginner_friendly,
  cd.level_min,
  cd.level_max,
  cd.focus,
  st.review_count,
  st.avg_rating,
  st.star5, st.star4, st.star3, st.star2, st.star1,
  st.top_tags,
  (select count(*)::int
     from sessions s
     join session_participants sp on sp.session_id = s.id
    where sp.profile_id = p.id and sp.role = 'owner'
      and s.status = 'completed'
      and s.type in ('paid_hit', 'lesson')) as completed_paid_sessions,
  rt.median_response_minutes
from profiles p
left join coach_details cd on cd.profile_id = p.id
left join coach_review_stats st on st.coach_id = p.id
left join lateral (
  select case when count(*) >= 5
    then percentile_cont(0.5) within group (
           order by extract(epoch from (answered.responded - answered.created)) / 60.0
         )::int
    end as median_response_minutes
  from (
    select r.created_at as created,
           coalesce(r.responded_at,
                    case when r.last_offer_by = 'owner' then r.updated_at end) as responded
      from requests r
      join listings l on l.id = r.listing_id
     where l.owner_id = p.id
  ) answered
  where answered.responded is not null
) rt on true
where p.offers_paid_hits or p.offers_lessons;

-- Common places for a provider: the courts their sessions and
-- listings have actually used, most-used first. Court identity is
-- already public directory data.
create view public.coach_places as
select owner_id as coach_id, court_id, name, uses from (
  select l.owner_id, c.id as court_id, c.name, count(*) as uses,
         row_number() over (partition by l.owner_id order by count(*) desc, c.name) as rn
    from listings l
    join courts c on c.id = l.court_id
   where l.type in ('paid_hit', 'lesson')
   group by l.owner_id, c.id, c.name
) t where rn <= 3;

-- Sessions the caller can still act on after the fact: ended,
-- provider-led, and either awaiting an outcome or awaiting a
-- review. Drives the Schedule "Review coach" affordances.
create view public.my_review_prompts with (security_invoker = true) as
select
  s.id as session_id,
  s.type as service_type,
  s.start_at + make_interval(mins => s.duration_min) as ended_at,
  s.start_at + make_interval(mins => s.duration_min) + interval '14 days' as window_closes_at,
  prov.profile_id as coach_id,
  pp.display_name as coach_name,
  (o.id is not null) as outcome_recorded,
  o.outcome as outcome,
  (r.id is not null) as review_submitted,
  r.status as review_status
from sessions s
join session_participants me   on me.session_id = s.id and me.profile_id = auth.uid()
                              and me.role = 'requester'
join session_participants prov on prov.session_id = s.id and prov.role = 'owner'
join profiles pp on pp.id = prov.profile_id
left join session_outcomes o on o.session_id = s.id and o.participant_id = auth.uid()
left join reviews r on r.session_id = s.id and r.reviewer_id = auth.uid()
where s.type in ('paid_hit', 'lesson')
  and s.status in ('confirmed', 'completed')
  and s.start_at + make_interval(mins => s.duration_min) < now()
  and not public.is_user_blocked(auth.uid(), prov.profile_id);

-- ---------- grants ----------
grant select on public.services, public.coach_details, public.user_blocks,
                public.session_outcomes, public.reviews, public.review_responses,
                public.review_reports, public.profile_reports,
                public.coach_reviews_public,
                public.coach_review_stats, public.coach_profiles,
                public.coach_places, public.my_review_prompts
  to authenticated;
grant all on public.services, public.coach_details, public.user_blocks,
             public.session_outcomes, public.reviews, public.review_responses,
             public.review_reports, public.profile_reports
  to service_role;

revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated, service_role;
