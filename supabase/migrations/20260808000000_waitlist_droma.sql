-- ============================================================
-- Droma landing page waitlist fields.
--
-- Extends the existing waitlist with role + sport (the Droma form
-- asks for both) and adds join_waitlist_v2. The original
-- join_waitlist RPC keeps working for anything still calling it.
-- Same trust model: no table policies, RPC is the only door.
-- ============================================================

alter table public.waitlist
  add column if not exists role  text check (char_length(role)  <= 30),
  add column if not exists sport text check (char_length(sport) <= 40);

create or replace function public.join_waitlist_v2(
  p_email  text,
  p_area   text default null,
  p_role   text default null,
  p_sport  text default null,
  p_source text default 'droma-landing'
) returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_email text := lower(btrim(p_email));
begin
  if v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'invalid_email';
  end if;

  insert into public.waitlist (email, area, role, sport, source)
  values (
    v_email,
    nullif(btrim(p_area), ''),
    nullif(btrim(p_role), ''),
    nullif(btrim(p_sport), ''),
    coalesce(nullif(btrim(p_source), ''), 'droma-landing')
  )
  -- Re-submitting the same address updates the details instead of
  -- erroring: the visitor should just see "you're on the list".
  on conflict (email) do update
    set area  = coalesce(excluded.area,  waitlist.area),
        role  = coalesce(excluded.role,  waitlist.role),
        sport = coalesce(excluded.sport, waitlist.sport);
end
$$;

revoke all on function public.join_waitlist_v2(text, text, text, text, text) from public;
grant execute on function public.join_waitlist_v2(text, text, text, text, text) to anon, authenticated;
