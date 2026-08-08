/**
 * Shared scroll/interaction state for the coordinated WebGL narrative.
 *
 * DOM sections write progress values here from their ScrollTriggers;
 * the Three.js scene reads them every frame. A plain mutable singleton
 * keeps this out of React's render cycle entirely — nothing re-renders
 * at scroll speed.
 */

export interface SceneState {
  /** 0→1 progress through the hero (mark floating → starting to open). */
  heroT: number;
  /** 0→1 progress through "The invisible network" (mark → field of nodes). */
  networkT: number;
  /** 0→1 as the network section scrolls off — fades the field out. */
  networkOut: number;
  /** 0→1 progress through the multi-sport morph. */
  sportT: number;
  /** 0→1 progress through the finale (network → mark contraction). */
  finaleT: number;
  /** Which narrative section currently owns the canvas. */
  phase: "hero" | "network" | "sport" | "finale";
  /** Normalized pointer, −1…1 from viewport center. */
  pointerX: number;
  pointerY: number;
  /** True when any canvas-backed section is on screen. */
  canvasOn: boolean;
  /** True while the hero's green endpoint is hovered. */
  endpointHover: boolean;
  /** Set once the waitlist submits successfully → endpoint completes its route. */
  celebrate: boolean;
  /** Timestamp (performance.now) when celebrate flipped true. */
  celebrateAt: number;
}

export const sceneState: SceneState = {
  heroT: 0,
  networkT: 0,
  networkOut: 0,
  sportT: 0,
  finaleT: 0,
  phase: "hero",
  pointerX: 0,
  pointerY: 0,
  canvasOn: true,
  endpointHover: false,
  celebrate: false,
  celebrateAt: 0,
};

export function startCelebration() {
  if (!sceneState.celebrate) {
    sceneState.celebrate = true;
    sceneState.celebrateAt = performance.now();
  }
}
