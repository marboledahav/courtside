# Courtside (placeholder title)


The fastest way for tennis players to find, schedule, and book local tennis sessions.
Free hits, paid hits, and lessons — one profile, one map, no endless messaging.

**Stack:** SwiftUI (iOS) + Supabase (Postgres/PostGIS, Auth, Edge Functions).

## Repo layout

```
apps/ios/            # SwiftUI app (Phase 2)
supabase/
  migrations/        # timestamped SQL, forward-only — the schema source of truth
  seed.sql           # local dev fixtures: courts + test users
docs/product-spec.md # product one-pager
scripts/
  prove_loop.sql     # end-to-end proof of the core loop, run against local db
  prove_loop.sh      # runner
```

## Local development

Requires a container runtime (Colima: `colima start`) and the Supabase CLI.

```bash
supabase start        # boot local stack (Postgres, Auth, Studio)
supabase db reset     # apply all migrations + seed
./scripts/prove_loop.sh   # prove the full product loop end to end
psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -f scripts/demo_state.sql  # demo data
```

Local Studio: http://127.0.0.1:54323
Test users (local only): alice@dev.local / bob@dev.local / carol@dev.local, password `password123`.

### iOS app

```bash
cd apps/ios && xcodegen generate && open Courtside.xcodeproj
```

Run on any iOS 17+ simulator (`⌘R`). The app talks to the local Supabase stack.
Dev-only launch env vars: `AUTOLOGIN=alice|bob|carol`, `START_TAB=0..3`
(prefix with `SIMCTL_CHILD_` when launching via `simctl`).
`Courtside.xcodeproj` is generated — edit `project.yml`, not the project.

## Rules

1. **Schema changes are migration files only.** Never edit schema in the dashboard.
2. **Writes go through RPCs** (`security definer` functions). RLS policies are read-only guards.
3. **Exact locations never leave the database.** Public map points are grid-snapped copies.
4. Migrations must stay backward-compatible while old TestFlight builds are live: add, don't rename/drop.
