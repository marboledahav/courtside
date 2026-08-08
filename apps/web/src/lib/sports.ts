/** Sports cycled through the multi-sport morph, in narrative order. */
export const SPORTS = [
  { id: "tennis", name: "Tennis" },
  { id: "pickleball", name: "Pickleball" },
  { id: "basketball", name: "Basketball" },
  { id: "soccer", name: "Soccer" },
  { id: "running", name: "Running" },
  { id: "golf", name: "Golf" },
] as const;

export type SportId = (typeof SPORTS)[number]["id"];

/** Map multi-sport scroll progress (0→1) to a sport index. */
export function sportIndexAt(t: number): number {
  const clamped = Math.min(0.999, Math.max(0, t));
  return Math.floor(clamped * SPORTS.length);
}
