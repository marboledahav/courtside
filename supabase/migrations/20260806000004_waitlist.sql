-- ============================================================
-- Pre-launch waitlist for the landing page.
--
-- Anonymous visitors can join but can never read the list: the table
-- has no select policy and the write goes through a security-definer
-- RPC, matching the client-writes-via-RPC invariant.
-- ============================================================

create table public.waitlist (
  id         uuid primary key default gen_random_uuid(),
  email      text not null unique check (position('@' in email) > 1
                                         and char_length(email) <= 320),
  area       text check (char_length(area) <= 120),
  source     text check (char_length(source) <= 60),
  created_at timestamptz not null default now()
);

alter table public.waitlist enable row level security;
-- No policies: PostgREST cannot read or write this table directly.
-- The RPC below is the only door.

create or replace function public.join_waitlist(
  p_email  text,
  p_area   text default null,
  p_source text default 'landing'
) returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_email text := lower(btrim(p_email));
begin
  if v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'invalid_email';
  end if;

  insert into public.waitlist (email, area, source)
  values (v_email, nullif(btrim(p_area), ''), coalesce(nullif(btrim(p_source), ''), 'landing'))
  -- Re-submitting the same address is a no-op, not an error: the
  -- visitor should just see "you're on the list".
  on conflict (email) do nothing;
end
$$;

revoke all on function public.join_waitlist(text, text, text) from public;
grant execute on function public.join_waitlist(text, text, text) to anon, authenticated;
