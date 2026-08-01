# Courtside — agent notes

Tennis marketplace MVP. iOS (SwiftUI) + Supabase. Spec: docs/product-spec.md.

## Conventions
- All schema changes = new timestamped file in supabase/migrations/. Never edit applied migrations, never use the dashboard for DDL.
- Client writes go through `security definer` RPCs (create_listing, create_request, accept_request, ...). RLS policies are select-only + profile self-update. Keep it that way.
- Reads for the app go through views: listings_map, my_hits, connections.
- Privacy invariant: exact coordinates live only in profiles_private / listing_private. Public tables carry grid-snapped points (fuzz_point, ~500m grid). Never join private tables into a client-readable view.
- Enum-ish domain values are Postgres enums. Adding values is fine (ALTER TYPE ... ADD VALUE); renaming/removing is not.
- Session overlap safety = exclusion constraint on session_participants (btree_gist). Don't replace with app logic.

## Verify
- `supabase db reset` must complete clean.
- `./scripts/prove_loop.sh` must print ALL CHECKS PASSED. Extend it when adding flows.
