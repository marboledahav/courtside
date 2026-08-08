# droma — marketing site

The interactive 3D landing page for Droma, the map-first marketplace and
local activity network for sports. Next.js + React Three Fiber + GSAP.
Supersedes `apps/landing` (the old Playzen page).

## Run it

```bash
npm install
npm run dev        # http://localhost:3000
```

Production:

```bash
npm run build && npm run start
```

Checks: `npm run lint` and `npx tsc --noEmit`.

No environment variables are required in development — the waitlist
accepts submissions and logs them instead of storing them.

## Architecture

```
src/
  app/                 Next.js App Router: page, layout, metadata,
                       privacy/terms, api/waitlist, OG image + icons
  components/
    brand/             DromaMark (course mark), DromaWordmark (lockup)
    sections/          Hero, Network, HowItWorks, ModesMap, Marketplace,
                       MultiSport, Passport, Mission, FinalCta
    ui/                PhoneFrame + illustrative app screens (map,
                       composer, matches, confirmed session)
  three/               The single WebGL canvas and its scene graph
  lib/                 Brand geometry, sports registry & linework,
                       scroll state, waitlist adapter, analytics
```

### The one-canvas scroll narrative

One fixed, transparent WebGL canvas (`three/SceneMount.tsx`) sits behind
the page. Dark "cinematic" sections (`.on-canvas`) reveal it; white
product sections cover it. DOM sections stream their scroll progress
into a mutable singleton (`lib/scrollState.ts`) via GSAP ScrollTrigger;
the Three.js scene reads it in `useFrame`, so nothing re-renders at
scroll speed.

Scene phases, all derived from one geometry module:

1. **Hero** — the course mark as ceramic tube splines (draws itself in,
   cursor parallax, hover-reactive endpoint, ambient depth nodes).
2. **Network** — the mark unfolds onto a map-like field: instanced
   nodes, abstract street linework, labeled examples (drei `Html`), and
   a green route resolving at an open session.
3. **Multi-sport** — hairline field geometry morphs tennis → pickleball
   → basketball → soccer → running → golf (`lib/sportGeometry.ts`
   normalizes every sport to the same line/point structure so any sport
   lerps into any other).
4. **Finale** — the network contracts back into the mark; a successful
   waitlist submission sends a green runner along the route into the
   endpoint.

Rendering is `frameloop="demand"`: a visibility loop invalidates frames
only while a canvas-backed section is on screen. DPR is capped at 1.75
and drops to 1 under drei's `PerformanceMonitor` decline signal.

### Brand geometry — single source of truth

`lib/dromaGeometry.ts` holds the measured mark (bowl spline, stem,
rings, baseline) in a 480×480 box. The SVG logo, the lockup wordmark,
the favicon/OG images, and the 3D tube curves are all generated from
those numbers — edit once, everything matches. The wordmark
(`DromaWordmark`) is the mark-as-"d" followed by monoline "roma" built
on the same stroke and x-height grid.

### Brand tokens

Defined in `app/globals.css`: `--white #FFFFFF`, `--black #0A0A0A`,
`--gray #F2F4F7`, `--forest #0E2A1F`, `--green #22C55E`, plus derived
cool grays and forest tones. No warm neutrals — if a color isn't in the
forest, gray, or green families, it doesn't belong.

## Accessibility & fallbacks

- Reduced motion **or** missing WebGL sets `<html data-webgl="no">`:
  the canvas never mounts, canvas sections get static forest
  backgrounds, scroll runways collapse, and content reads top-to-bottom.
- Skip link, semantic landmarks, labeled sections, keyboard-operable
  tabs (roving tabindex in the map demo), visible focus states, and
  `aria-live` form status.
- Phone mockups are `role="img"` figures with descriptive labels;
  their internals are decorative.

## Waitlist

- Client → `POST /api/waitlist` → `lib/waitlist.ts` adapter.
- With `SUPABASE_URL` + `SUPABASE_ANON_KEY` set (see `.env.example`),
  the adapter calls the `join_waitlist_v2` security-definer RPC.
  The table has no read policies; the anon key can only insert via the
  RPC. Duplicate emails upsert quietly.
- Schema: `supabase/migrations/20260808000000_waitlist_droma.sql`
  (adds `role`/`sport` columns + the v2 RPC on top of the original
  waitlist migration). Apply with `supabase db push` / `db reset`.
- Without credentials, submissions are accepted and logged server-side
  so the full success flow works locally.

## Analytics hooks

`lib/analytics.ts` dispatches `droma:track` CustomEvents
(`cta_join_click`, `mode_change`, `chapter_change`, `waitlist_submit`,
`waitlist_success`, …). Subscribe from any provider:

```js
window.addEventListener("droma:track", (e) => posthog.capture(e.detail.event, e.detail.props));
```

## Replacing product screens

The phone content in `components/ui/screens.tsx` is hand-built DOM (so
it stays sharp and animatable). To showcase real app screenshots
instead, drop images into `public/` and render them inside
`PhoneFrame` in place of a screen component — the frame handles the
device chrome and accessibility labeling.

## Deploy

Standard Next.js app — deploy `apps/web` on Vercel (or any Node host):

- Root directory: `apps/web`
- Env vars: `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `NEXT_PUBLIC_SITE_URL`
- `npm run build` is the only build step; sitemap, robots, OG image and
  icons are generated by the App Router at build time.
