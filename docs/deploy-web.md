# Putting droma.app live

The site is `apps/web` inside this monorepo. Vercel needs to be told
that — everything else is autodetected.

## First deploy (dashboard — easiest)

1. Go to <https://vercel.com/new> and import `marboledagit/courtside`.
2. **Set Root Directory to `apps/web`.** This is the only setting that
   matters; without it Vercel builds the repo root and fails.
3. Framework preset should read "Next.js". Leave build/install alone.
4. Add environment variables (all optional for a first deploy — see
   below). Deploy.

You get a `*.vercel.app` URL immediately. Every later push to `main`
redeploys automatically; pull requests get preview URLs.

## First deploy (CLI)

```bash
vercel login
```

Then, from the repo:

```bash
cd apps/web && vercel --prod
```

Answer "yes" to link, pick the scope, and accept `apps/web` as the root.

## Environment variables

Set in Vercel → Project → Settings → Environment Variables. None are
required to render the site; the waitlist degrades gracefully.

| Variable | Needed for | If missing |
| --- | --- | --- |
| `SUPABASE_URL` | Storing waitlist signups | Signups are accepted and logged, not stored |
| `SUPABASE_ANON_KEY` | Same | Same |
| `NEXT_PUBLIC_SITE_URL` | Canonical URL in metadata, sitemap, OG tags | Falls back to `https://droma.app` |

Both Supabase values come from Project Settings → API on the **cloud**
project (not the local stack). The anon key is safe here: the waitlist
table has no read policies, so it can only reach `join_waitlist_v2`.

Before real signups store anything, apply the migration to the cloud
database:

```bash
supabase db push
```

That adds `role`/`sport` to `waitlist` and creates `join_waitlist_v2`
(`supabase/migrations/20260808000000_waitlist_droma.sql`).

## Custom domain

Vercel → Project → Settings → Domains → add `droma.app`. Vercel prints
the exact A / CNAME records to set at the registrar; TLS is automatic
once DNS resolves. Then set `NEXT_PUBLIC_SITE_URL=https://droma.app` and
redeploy so metadata, sitemap, and OG tags use the real host.

## The old landing page

`apps/landing` is the previous static Playzen page. If a Vercel project
already points at it, either repoint that project's Root Directory to
`apps/web` or delete it — don't leave both serving the same domain.
