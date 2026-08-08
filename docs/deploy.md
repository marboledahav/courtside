# Deploy runbook

From local-only to a TestFlight build people can install. Do these in
order; each step is safe to stop at.

## 1. Hosted Supabase

One-time, from the repo root:

```bash
supabase login
```

Then create the project (dashboard → New project). Pick the region
closest to the launch neighborhood — `us-west-1` for Los Angeles.
Save the database password somewhere real; it is shown once.

```bash
supabase link --project-ref <your-project-ref>
supabase db push
```

`db push` applies `supabase/migrations/` in order. It does **not** run
`supabase/seed.sql` — that file is local-only fixtures (test users
alice/bob/carol) and must never reach production.

Seed the court directory:

```bash
psql "$SUPABASE_DB_URL" -f scripts/seed_courts_prod.sql
```

The connection string is in the dashboard under Project Settings →
Database → Connection string (URI). The script is idempotent, so
re-running it after editing court data is safe.

### Auth settings (dashboard → Authentication)

- Turn **on** "Confirm email" before real users sign up.
- Set Site URL to the landing page domain once it exists.
- Email/password is the MVP method; Sign in with Apple is deferred
  until Apple Developer enrollment completes.

### Cost

The free tier **pauses a project after ~7 days of inactivity**, which
silently breaks testers. Upgrade to Pro ($25/mo) before external
TestFlight goes out.

## 2. App configuration

Release builds read the cloud project from a gitignored xcconfig:

```bash
cp apps/ios/Config/Production.xcconfig.example apps/ios/Config/Production.xcconfig
```

Fill in `SUPABASE_URL` (host only, no `https://` — xcconfig treats
`//` as a comment) and `SUPABASE_ANON_KEY` from Project Settings → API.
The anon key is a publishable client key guarded by RLS, not a secret;
it stays out of git so the repo carries no project identifiers.

Debug builds ignore all of this and keep using `127.0.0.1:54321`.

Verify the wiring before archiving:

```bash
cd apps/ios && xcodegen generate
xcodebuild -project Courtside.xcodeproj -scheme Courtside -configuration Release -sdk iphonesimulator build
```

## 3. Before the first upload

- **Apple Developer Program** enrollment ($99/yr) must be approved.
- **App icon** — the asset catalog has none yet; uploads are rejected
  without a 1024pt icon.
- **Name and bundle ID** lock in effectively at first upload. Today:
  `life.arb.courtside`, display name "Courtside". The Passport module
  reads "Playzen" from a single `passportBrand` constant, so renaming
  is a small change — but do it *before* uploading.
- App Store Connect → privacy: the app collects email and display name
  (account), no device location (the map area is user-chosen).
- `ITSAppUsesNonExemptEncryption = false` is already in `project.yml`.

## 4. Archive and distribute

Xcode → Product → Archive → Distribute App → TestFlight & App Store.
Use the GUI for the first upload.

- **Internal testers** (up to 100 Apple IDs on the team): available
  within minutes of processing, no review. This is the path to your
  own phone.
- **External testers** (up to 10,000): needs a one-time Beta App
  Review, usually 1–2 days. Include a working demo account in the
  review notes — reviewers cannot sign up for a marketplace with no
  listings in it.

## 5. Landing page

Static, no build step, lives in `apps/landing/`.

```bash
cd apps/landing
cp config.js config.js   # already committed with empty values
vercel                   # or: import the repo at vercel.com, root apps/landing
```

Fill `config.js` with the same `supabaseUrl` / `supabaseAnonKey` as the
app. Until they're set, the form politely says the waitlist isn't
connected rather than failing silently.

Signups go through the `join_waitlist` RPC — the `waitlist` table has
no read policy, so a visitor holding the anon key still cannot read the
list. Emails are lowercased, trimmed, and deduped.

Read the list from the dashboard SQL editor:

```sql
select email, area, created_at from waitlist order by created_at desc;
```

## 6. Known gaps at first TestFlight

Real, and fine for a beta — but say them in the tester notes:

- No push notifications: testers must open Schedule to see requests.
- No payments: paid listings carry a rate or "discuss after request";
  money changes hands off-platform.
- Courts are seeded for the launch neighborhood only, with approximate
  coordinates (`tier = imported`, `verification = unverified`).
