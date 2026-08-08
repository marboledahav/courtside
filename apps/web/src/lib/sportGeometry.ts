/**
 * Abstract sport-field linework for the multi-sport morph.
 *
 * Every sport is authored as a set of polylines in a shared plane
 * coordinate system (x right, y "north", roughly ±4 × ±2.6), then
 * normalized into a fixed structure — LINE_COUNT lines × LINE_POINTS
 * points — so any sport can morph smoothly into any other by index.
 */

export interface Pt2 {
  x: number;
  y: number;
}

export const LINE_COUNT = 10;
export const LINE_POINTS = 72;

/* ---------- primitive builders ---------- */

function rect(cx: number, cy: number, w: number, h: number): Pt2[] {
  const x0 = cx - w / 2;
  const y0 = cy - h / 2;
  return [
    { x: x0, y: y0 },
    { x: x0 + w, y: y0 },
    { x: x0 + w, y: y0 + h },
    { x: x0, y: y0 + h },
    { x: x0, y: y0 },
  ];
}

function line(x1: number, y1: number, x2: number, y2: number): Pt2[] {
  return [
    { x: x1, y: y1 },
    { x: x2, y: y2 },
  ];
}

function arc(
  cx: number,
  cy: number,
  r: number,
  fromDeg: number,
  toDeg: number,
  segments = 48
): Pt2[] {
  const pts: Pt2[] = [];
  for (let i = 0; i <= segments; i++) {
    const a = ((fromDeg + ((toDeg - fromDeg) * i) / segments) * Math.PI) / 180;
    pts.push({ x: cx + r * Math.cos(a), y: cy + r * Math.sin(a) });
  }
  return pts;
}

function circle(cx: number, cy: number, r: number): Pt2[] {
  return arc(cx, cy, r, 0, 360, 64);
}

/** Stadium/oval loop (running-track lane). */
function stadium(cx: number, cy: number, straight: number, r: number): Pt2[] {
  const h = straight / 2;
  return [
    ...arc(cx + h, cy, r, -90, 90, 32),
    ...arc(cx - h, cy, r, 90, 270, 32),
    { x: cx + h, y: cy - r },
  ];
}

/** Organic closed blob (golf green contour). */
function blob(cx: number, cy: number, r: number, wobble: number, seed: number): Pt2[] {
  const pts: Pt2[] = [];
  const n = 64;
  for (let i = 0; i <= n; i++) {
    const a = (i / n) * Math.PI * 2;
    const w =
      1 +
      wobble * Math.sin(a * 2 + seed) * 0.6 +
      wobble * Math.sin(a * 3 + seed * 2.7) * 0.4;
    pts.push({ x: cx + r * w * Math.cos(a), y: cy + r * w * 0.78 * Math.sin(a) });
  }
  return pts;
}

/* ---------- sports ---------- */

function tennis(): Pt2[][] {
  const W = 7.4;
  const H = 3.4;
  const single = H * 0.77;
  const service = W * 0.27;
  return [
    rect(0, 0, W, H),
    line(-W / 2, single / 2, W / 2, single / 2),
    line(-W / 2, -single / 2, W / 2, -single / 2),
    line(0, -H / 2, 0, H / 2), // net
    line(-service, -single / 2, -service, single / 2),
    line(service, -single / 2, service, single / 2),
    line(-service, 0, service, 0), // center service line
    line(-W / 2, 0, -W / 2 + 0.18, 0), // center marks
    line(W / 2 - 0.18, 0, W / 2, 0),
  ];
}

function pickleball(): Pt2[][] {
  const W = 5.4;
  const H = 2.7;
  const kitchen = W * 0.16;
  return [
    rect(0, 0, W, H),
    line(0, -H / 2, 0, H / 2), // net
    line(-kitchen, -H / 2, -kitchen, H / 2),
    line(kitchen, -H / 2, kitchen, H / 2),
    line(-W / 2, 0, -kitchen, 0),
    line(kitchen, 0, W / 2, 0),
  ];
}

function basketball(): Pt2[][] {
  const W = 6.4;
  const H = 4.4;
  const keyW = 1.9;
  const keyH = 1.5;
  const hoopX = -W / 2 + 0.5;
  return [
    rect(0, 0, W, H),
    circle(0, 0, 0.75), // center circle at right edge → keep center for symmetry
    rect(-W / 2 + keyW / 2, 0, keyW, keyH), // key
    arc(-W / 2 + keyW, 0, keyH / 2, -90, 90), // free-throw semicircle
    arc(hoopX, 0, 2.05, -76, 76), // three-point arc
    line(-W / 2, H / 2 - 0.9, -W / 2 + 0.32, H / 2 - 0.9),
    line(-W / 2, -H / 2 + 0.9, -W / 2 + 0.32, -H / 2 + 0.9),
  ];
}

function soccer(): Pt2[][] {
  const W = 7.6;
  const H = 4.6;
  const boxW = 1.5;
  const boxH = 2.5;
  return [
    rect(0, 0, W, H),
    line(0, -H / 2, 0, H / 2), // halfway
    circle(0, 0, 0.85), // center circle
    rect(-W / 2 + boxW / 2, 0, boxW, boxH), // penalty area
    rect(-W / 2 + 0.3, 0, 0.6, 1.2), // goal area
    arc(-W / 2 + 1.0, 0, 0.75, -55, 55), // penalty arc
    rect(W / 2 - boxW / 2, 0, boxW, boxH),
    arc(W / 2 - 1.0, 0, 0.75, 125, 235),
  ];
}

function running(): Pt2[][] {
  const lanes: Pt2[][] = [];
  for (let i = 0; i < 5; i++) {
    lanes.push(stadium(0, 0, 3.6, 1.05 + i * 0.34));
  }
  // start line across the lanes
  lanes.push(line(1.8, -1.05, 1.8, -2.41));
  return lanes;
}

function golf(): Pt2[][] {
  return [
    blob(1.6, -0.2, 1.5, 0.16, 1.2), // green outer contour
    blob(1.5, -0.15, 1.05, 0.14, 2.9),
    blob(1.42, -0.1, 0.62, 0.12, 4.4),
    circle(1.3, 0.05, 0.09), // the cup
    // approach trajectory: a rising-falling flight path drawn flat
    arc(-1.15, -3.35, 4.1, 47, 82, 56),
    // fairway edge hints
    blob(-2.4, -0.4, 1.15, 0.2, 6.1),
  ];
}

/* ---------- normalization & morphing ---------- */

function polylineLength(pts: Pt2[]): number {
  let len = 0;
  for (let i = 1; i < pts.length; i++) {
    len += Math.hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y);
  }
  return len;
}

/** Resample a polyline to exactly LINE_POINTS points by arc length. */
function resample(pts: Pt2[]): Pt2[] {
  const total = polylineLength(pts);
  if (total === 0) {
    return Array.from({ length: LINE_POINTS }, () => ({ ...pts[0] }));
  }
  const out: Pt2[] = [{ ...pts[0] }];
  let segIdx = 0;
  let segStartDist = 0;
  for (let i = 1; i < LINE_POINTS; i++) {
    const target = (total * i) / (LINE_POINTS - 1);
    while (segIdx < pts.length - 2) {
      const segLen = Math.hypot(
        pts[segIdx + 1].x - pts[segIdx].x,
        pts[segIdx + 1].y - pts[segIdx].y
      );
      if (segStartDist + segLen >= target) break;
      segStartDist += segLen;
      segIdx++;
    }
    const a = pts[segIdx];
    const b = pts[segIdx + 1];
    const segLen = Math.hypot(b.x - a.x, b.y - a.y) || 1;
    const f = Math.min(1, Math.max(0, (target - segStartDist) / segLen));
    out.push({ x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f });
  }
  return out;
}

/**
 * Normalize a sport into LINE_COUNT × LINE_POINTS. Longest lines first
 * (so major shapes morph into major shapes); missing lines collapse to
 * a point at the field center-edge so they draw in/out gracefully.
 */
function normalize(sport: Pt2[][]): Pt2[][] {
  const sorted = [...sport].sort((a, b) => polylineLength(b) - polylineLength(a));
  const out: Pt2[][] = [];
  for (let i = 0; i < LINE_COUNT; i++) {
    if (i < sorted.length) {
      out.push(resample(sorted[i]));
    } else {
      const anchor = sorted[i % sorted.length][0];
      out.push(Array.from({ length: LINE_POINTS }, () => ({ ...anchor })));
    }
  }
  return out;
}

const BUILDERS = [tennis, pickleball, basketball, soccer, running, golf];

/** Normalized geometry per sport, aligned with SPORTS order. */
export const SPORT_LINES: Pt2[][][] = BUILDERS.map((b) => normalize(b()));
