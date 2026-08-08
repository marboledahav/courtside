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
