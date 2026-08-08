/**
 * Waitlist data adapter — server-side only.
 *
 * When Supabase credentials are present (SUPABASE_URL + SUPABASE_ANON_KEY),
 * submissions call the `join_waitlist_v2` security-definer RPC over
 * PostgREST. The waitlist table has no read policies, so the anon key can
 * do exactly one thing: add a row. Without credentials (local dev) the
 * adapter accepts submissions and logs them so the site works end-to-end.
 *
 * Schema: supabase/migrations/20260808000000_waitlist_droma.sql
 */

export interface WaitlistEntry {
  email: string;
  area?: string;
  role?: string;
  sport?: string;
}

export type WaitlistResult =
  | { ok: true; stored: "supabase" | "dev" }
  | { ok: false; error: "invalid_email" | "upstream" };

const EMAIL_RE = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

export function validateEntry(entry: WaitlistEntry): entry is WaitlistEntry {
  return (
    typeof entry.email === "string" &&
    entry.email.length <= 320 &&
    EMAIL_RE.test(entry.email.trim())
  );
}

export async function submitWaitlist(entry: WaitlistEntry): Promise<WaitlistResult> {
  if (!validateEntry(entry)) return { ok: false, error: "invalid_email" };

  const url = process.env.SUPABASE_URL;
  const anonKey = process.env.SUPABASE_ANON_KEY;

  if (!url || !anonKey) {
    console.info("[waitlist:dev] no Supabase credentials — accepted locally:", {
      email: entry.email,
      area: entry.area,
      role: entry.role,
      sport: entry.sport,
    });
    return { ok: true, stored: "dev" };
  }

  try {
    const res = await fetch(`${url}/rest/v1/rpc/join_waitlist_v2`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: anonKey,
        Authorization: `Bearer ${anonKey}`,
      },
      body: JSON.stringify({
        p_email: entry.email.trim(),
        p_area: entry.area?.slice(0, 120) ?? null,
        p_role: entry.role?.slice(0, 30) ?? null,
        p_sport: entry.sport?.slice(0, 40) ?? null,
        p_source: "droma-landing",
      }),
      // The RPC is idempotent (duplicate emails no-op), so retries are safe.
      cache: "no-store",
    });

    if (!res.ok) {
      const body = await res.text();
      if (body.includes("invalid_email")) return { ok: false, error: "invalid_email" };
      console.error("[waitlist] upstream error", res.status, body.slice(0, 300));
      return { ok: false, error: "upstream" };
    }
    return { ok: true, stored: "supabase" };
  } catch (err) {
    console.error("[waitlist] network error", err);
    return { ok: false, error: "upstream" };
  }
}
