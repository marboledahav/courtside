import {
  COURSE_PATH,
  STEM_PATH,
  MARK_STROKE,
  NODE_RING,
  END_RING,
} from "@/lib/dromaGeometry";

/**
 * The "droma" lockup: the course mark itself is the lowercase "d",
 * followed by monoline "roma" built on the same grid — letter circles
 * share the bowl's 290-unit x-height and the mark's 22-unit stroke, so
 * the whole word reads as one continuous route system.
 *
 * Baseline y=430, x-height top y=140, circle centerline r=134.
 */
const W = MARK_STROKE; // 22
const R_CIRCLE = 134;
const CY = 285; // circle centers (= mark bowl center height)
const X_TOP = 151; // x-height stem cap centerline (cap lands on 140)
const BASE = 419; // baseline stem cap centerline (cap lands on 430)

export function DromaWordmark({
  className,
  title = "droma",
}: {
  className?: string;
  title?: string | null;
}) {
  return (
    <svg
      viewBox="0 0 1798 480"
      className={className}
      role={title ? "img" : undefined}
      aria-label={title ?? undefined}
      aria-hidden={title ? undefined : true}
      fill="none"
      stroke="currentColor"
      strokeWidth={W}
      strokeLinecap="round"
    >
      {/* d — the course mark */}
      <path d={COURSE_PATH} />
      <path d={STEM_PATH} />
      <circle cx={NODE_RING.cx} cy={NODE_RING.cy} r={NODE_RING.r} strokeWidth={NODE_RING.stroke} />
      <circle
        cx={END_RING.cx}
        cy={END_RING.cy}
        r={END_RING.r}
        stroke="var(--green, #22C55E)"
        strokeWidth={END_RING.stroke}
      />

      {/* r — stem + shoulder springing to x-height */}
      <path d={`M 510 ${X_TOP} L 510 ${BASE}`} />
      <path d={`M 510 ${X_TOP + 118} A 118 118 0 0 1 628 ${X_TOP}`} />

      {/* o */}
      <circle cx={832} cy={CY} r={R_CIRCLE} />

      {/* m — two arches on three stems */}
      <path d={`M 1036 ${BASE} L 1036 ${CY - 40} A 97 97 0 0 1 1230 ${CY - 40} L 1230 ${BASE}`} />
      <path d={`M 1230 ${CY - 40} A 97 97 0 0 1 1424 ${CY - 40} L 1424 ${BASE}`} />

      {/* a — bowl + x-height stem */}
      <circle cx={1628} cy={CY} r={R_CIRCLE} />
      <path d={`M 1762 ${X_TOP} L 1762 ${BASE}`} />
    </svg>
  );
}
