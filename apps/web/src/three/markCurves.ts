import * as THREE from "three";
import {
  sampleCourse,
  sampleStem,
  toScene,
  NODE_RING,
  END_RING,
  MARK_STROKE,
  MARK_VIEWBOX,
} from "@/lib/dromaGeometry";

/** World-space height of the 3D mark. */
export const MARK_SIZE = 4;

const SCALE = MARK_SIZE / MARK_VIEWBOX;

/** Tube radius matching the drawn stroke weight. */
export const TUBE_RADIUS = (MARK_STROKE / 2) * SCALE; // ≈ 0.092

/** Very gentle z-relief — enough for light to model the tube without
 *  bending the drawn mark (it should read sharp, like the logo). */
function courseZ(t: number): number {
  return 0.055 * Math.sin(t * 2.9 + 0.55);
}

const COURSE_END_Z = courseZ(1);

function stemZ(t: number): number {
  // Ends exactly at the course's end depth so both strokes meet the ring.
  const a = 0.045;
  const phase = Math.asin(THREE.MathUtils.clamp(COURSE_END_Z / a, -1, 1)) - 2.1;
  return a * Math.sin(t * 2.1 + phase);
}

function toVec3(pts: { x: number; y: number }[], zAt: (t: number) => number): THREE.Vector3[] {
  return pts.map((p, i) => {
    const s = toScene(p, MARK_SIZE);
    return new THREE.Vector3(s.x, s.y, zAt(i / (pts.length - 1)));
  });
}

/** The course (curl → bowl → baseline) as a 3D curve. */
export function buildCourseCurve(): THREE.CatmullRomCurve3 {
  return new THREE.CatmullRomCurve3(toVec3(sampleCourse(150), courseZ), false, "catmullrom", 0.1);
}

/** The stem (drop → merge) as a 3D curve, trimmed to avoid coaxial overlap. */
export function buildStemCurve(): THREE.CatmullRomCurve3 {
  return new THREE.CatmullRomCurve3(toVec3(sampleStem(70, 6), stemZ), false, "catmullrom", 0.1);
}

export interface RingSpec {
  position: THREE.Vector3;
  radius: number;
  tube: number;
}

export function nodeRingSpec(): RingSpec {
  const c = toScene({ x: NODE_RING.cx, y: NODE_RING.cy }, MARK_SIZE);
  return {
    position: new THREE.Vector3(c.x, c.y, courseZ(0)),
    radius: NODE_RING.r * SCALE,
    tube: (NODE_RING.stroke / 2) * SCALE,
  };
}

export function endRingSpec(): RingSpec {
  const c = toScene({ x: END_RING.cx, y: END_RING.cy }, MARK_SIZE);
  return {
    position: new THREE.Vector3(c.x, c.y, COURSE_END_Z),
    radius: END_RING.r * SCALE,
    tube: (END_RING.stroke / 2) * SCALE,
  };
}

/** Evenly spaced points along both strokes — finale convergence targets. */
export function markScatterPoints(count: number): THREE.Vector3[] {
  const course = buildCourseCurve();
  const stem = buildStemCurve();
  const pts: THREE.Vector3[] = [];
  const courseShare = 0.68;
  const nCourse = Math.round(count * courseShare);
  for (let i = 0; i < nCourse; i++) {
    pts.push(course.getPointAt(i / Math.max(1, nCourse - 1)));
  }
  for (let i = 0; i < count - nCourse; i++) {
    pts.push(stem.getPointAt(i / Math.max(1, count - nCourse - 1)));
  }
  return pts;
}
