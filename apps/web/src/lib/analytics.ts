/**
 * Minimal analytics event hooks.
 *
 * Events are dispatched as `droma:track` CustomEvents (so any provider —
 * Plausible, PostHog, GA — can subscribe without touching call sites)
 * and logged in development. Wire a real provider by listening:
 *
 *   window.addEventListener("droma:track", (e) => provider.capture(e.detail))
 */

export type AnalyticsEvent =
  | "cta_join_click"
  | "cta_how_click"
  | "cta_offer_click"
  | "mode_change"
  | "chapter_change"
  | "waitlist_submit"
  | "waitlist_success"
  | "waitlist_error";

export function track(event: AnalyticsEvent, props?: Record<string, string | number>) {
  if (typeof window === "undefined") return;
  window.dispatchEvent(new CustomEvent("droma:track", { detail: { event, props } }));
  if (process.env.NODE_ENV !== "production") {
    console.debug(`[droma] ${event}`, props ?? "");
  }
}
