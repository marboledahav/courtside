/**
 * Droma course-mark geometry — single source of truth.
 *
 * The mark is an abstract lowercase "d" drawn as a route with two
 * origins and one destination:
 *
 *  - The "course": starts at a small ring node tucked inside the bowl's
 *    upper right, curls out over the top, sweeps counterclockwise down
 *    the left side and around the bottom, flattens into a baseline and
 *    runs right to the signal-green endpoint ring.
 *  - The "approach": the vertical stem descends and merges tangentially
 *    into the baseline with a wide corner, joining the course on its way
 *    to the same endpoint.
 *
 * All coordinates are measured from the supplied Droma app icon and
 * normalized into a 480×480 box. Everything (SVG logo, favicon,
 * Three.js splines) derives from these numbers so the mark is
 * pixel-identical across the site.
 */

export const MARK_VIEWBOX = 480;

/** Stroke width of the route line, in viewBox units. */
export const MARK_STROKE = 22;

/** Bowl circle (the "d" loop). */
export const BOWL = { cx: 186, cy: 285, r: 145 };

/** Baseline the bowl flattens into. */
export const BASELINE_Y = BOWL.cy + BOWL.r; // 430

/** Signal-green endpoint ring (the destination). */
export const END_RING = { cx: 420, cy: BASELINE_Y, r: 22, stroke: 17 };

/** Where the baseline stroke stops (outer edge of the endpoint ring). */
export const BASELINE_END_X = END_RING.cx - END_RING.r - END_RING.stroke / 2; // 389.5

/** Small origin ring at the start of the course (inside the bowl's shoulder). */
export const NODE_RING = { cx: 240, cy: 190, r: 20, stroke: 15 };

/** Vertical stem: descends and merges into the baseline with a wide corner. */
export const STEM = { x: 354, topY: 30, cornerR: 126 };

/** Where the stem's corner becomes tangent to the baseline. */
export const STEM_MERGE_X = STEM.x - STEM.cornerR; // 228

export interface Pt {
  x: number;
  y: number;
}

const DEG = Math.PI / 180;

function onBowl(angleDeg: number): Pt {
  return {
    x: BOWL.cx + BOWL.r * Math.cos(angleDeg * DEG),
    y: BOWL.cy + BOWL.r * Math.sin(angleDeg * DEG),
  };
}

/**
 * Course waypoints: ring exit → inward curl → over the top → around the
 * bowl → bottom tangent. A Catmull-Rom spline through these matches the
 * drawn mark; the straight baseline is appended separately.
 */
const COURSE_WAYPOINTS: Pt[] = [
  { x: NODE_RING.cx, y: NODE_RING.cy - NODE_RING.r }, // exits the ring upward
  { x: 224, y: 148 }, // curl
  onBowl(-82),
  onBowl(-95),
  onBowl(-110),
  onBowl(-125),
  onBowl(-140),
  onBowl(-155),
  onBowl(-170),
  onBowl(175),
  onBowl(160),
  onBowl(145),
  onBowl(130),
  onBowl(115),
  onBowl(100),
  onBowl(90), // bottom tangent point → baseline
];

/** Phantom tangent handles for the spline endpoints. */
const COURSE_HEAD: Pt = { x: NODE_RING.cx, y: NODE_RING.cy + 6 }; // tangent points up
const COURSE_TAIL: Pt = { x: BOWL.cx + 90, y: BASELINE_Y }; // tangent points right

/** Catmull-Rom (uniform) segment → cubic Bézier control points. */
function crSegment(p0: Pt, p1: Pt, p2: Pt, p3: Pt): [Pt, Pt] {
  return [
    { x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6 },
    { x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6 },
  ];
}

function r2(n: number): number {
  return Math.round(n * 100) / 100;
}

function buildCoursePath(): string {
  const pts = [COURSE_HEAD, ...COURSE_WAYPOINTS, COURSE_TAIL];
  let d = `M ${r2(pts[1].x)} ${r2(pts[1].y)}`;
  for (let i = 1; i < pts.length - 2; i++) {
    const [c1, c2] = crSegment(pts[i - 1], pts[i], pts[i + 1], pts[i + 2]);
    d += ` C ${r2(c1.x)} ${r2(c1.y)} ${r2(c2.x)} ${r2(c2.y)} ${r2(pts[i + 1].x)} ${r2(pts[i + 1].y)}`;
  }
  d += ` L ${r2(BASELINE_END_X)} ${BASELINE_Y}`;
  return d;
}

/** SVG path for the course: node → curl → around the bowl → endpoint. */
export const COURSE_PATH = buildCoursePath();

/** SVG path for the stem: top → down → wide corner merging into the baseline. */
export const STEM_PATH = [
  `M ${STEM.x} ${STEM.topY}`,
  `L ${STEM.x} ${BASELINE_Y - STEM.cornerR}`,
  `A ${STEM.cornerR} ${STEM.cornerR} 0 0 1 ${STEM_MERGE_X} ${BASELINE_Y}`,
].join(" ");

function sampleCr(p0: Pt, p1: Pt, p2: Pt, p3: Pt, t: number): Pt {
  const t2 = t * t;
  const t3 = t2 * t;
  return {
    x:
      0.5 *
      (2 * p1.x +
        (-p0.x + p2.x) * t +
        (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2 +
        (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * t3),
    y:
      0.5 *
      (2 * p1.y +
        (-p0.y + p2.y) * t +
        (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2 +
        (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * t3),
  };
}

/**
 * Sample the course (curl + bowl + baseline) as points in mark
 * coordinates, from the node ring to the endpoint ring.
 */
export function sampleCourse(segments = 140): Pt[] {
  const pts: Pt[] = [];
  const wp = [COURSE_HEAD, ...COURSE_WAYPOINTS, COURSE_TAIL];
  const nSeg = wp.length - 3;
  const lineLen = BASELINE_END_X - BOWL.cx;
  const splineShare = 0.82; // rough arc-length split spline vs baseline
  const perSeg = Math.max(3, Math.round((segments * splineShare) / nSeg));

  for (let i = 1; i <= nSeg; i++) {
    const from = i === 1 ? 0 : 1;
    for (let j = from; j <= perSeg; j++) {
      pts.push(sampleCr(wp[i - 1], wp[i], wp[i + 1], wp[i + 2], j / perSeg));
    }
  }
  const lineSegs = Math.max(4, segments - pts.length);
  for (let i = 1; i <= lineSegs; i++) {
    pts.push({ x: BOWL.cx + (lineLen * i) / lineSegs, y: BASELINE_Y });
  }
  return pts;
}

/**
 * Sample the stem (vertical + corner). `trim` stops the corner slightly
 * before the tangent merge — useful in 3D so coaxial tubes don't overlap.
 */
export function sampleStem(segments = 60, trim = 0): Pt[] {
  const pts: Pt[] = [];
  const straightLen = BASELINE_Y - STEM.cornerR - STEM.topY;
  const sweep = 90 - trim;
  const cornerLen = (sweep / 360) * 2 * Math.PI * STEM.cornerR;
  const total = straightLen + cornerLen;
  const straightSegs = Math.max(4, Math.round(segments * (straightLen / total)));
  const cornerSegs = Math.max(8, segments - straightSegs);

  for (let i = 0; i <= straightSegs; i++) {
    pts.push({ x: STEM.x, y: STEM.topY + (straightLen * i) / straightSegs });
  }
  // Corner arc: center (STEM.x − r, BASELINE_Y − r), from angle 0° to sweep°.
  const cc = { x: STEM.x - STEM.cornerR, y: BASELINE_Y - STEM.cornerR };
  for (let i = 1; i <= cornerSegs; i++) {
    const theta = ((sweep * i) / cornerSegs) * DEG;
    pts.push({
      x: cc.x + STEM.cornerR * Math.cos(theta),
      y: cc.y + STEM.cornerR * Math.sin(theta),
    });
  }
  return pts;
}

/**
 * Convert mark coordinates to a centered 3D-friendly space:
 * x right, y up, origin at the visual center, height ≈ `size`.
 */
export function toScene(p: Pt, size = 4): { x: number; y: number } {
  const cx = 240;
  const cy = 240;
  const s = size / MARK_VIEWBOX;
  return { x: (p.x - cx) * s, y: (cy - p.y) * s };
}
