import * as THREE from "three";

/** smoothstep clamped to [0,1]. */
export function ss(t: number, a: number, b: number): number {
  const x = THREE.MathUtils.clamp((t - a) / (b - a), 0, 1);
  return x * x * (3 - 2 * x);
}

export function easeInOut(x: number): number {
  return x < 0.5 ? 2 * x * x : 1 - (-2 * x + 2) ** 2 / 2;
}

/** Deterministic pseudo-random stream (stable node layouts). */
export function makeRng(seed: number) {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 4294967296;
  };
}

/** Hero mark's world position — written by the mark, read by the node field. */
export const heroMarkWorld = new THREE.Vector3(1.55, 0.05, 0);

/** True below the responsive breakpoint (updated by the rig each frame). */
export const layout = { mobile: false };

/**
 * World-space size of the camera frustum at `distance`. Portrait
 * viewports see a much narrower slice of the world than landscape ones
 * at the same FOV, so anything that must "fit the screen" is sized from
 * this rather than from a fixed number.
 */
export function visibleSize(fovDeg: number, distance: number, aspect: number) {
  const h = 2 * Math.tan((fovDeg * Math.PI) / 360) * distance;
  return { w: h * aspect, h };
}

/** Approximate world footprint of the mark at scale 1 (from the 480 box). */
export const MARK_WORLD = { w: 3.45, h: 3.52 };

/**
 * Live transform of the finale mark. FinaleMark owns it; NodeField
 * reads it so the contracting nodes land exactly on the drawn strokes
 * at whatever scale the viewport ended up using.
 */
export const finaleTransform = { scale: 1, y: 0.35 };
