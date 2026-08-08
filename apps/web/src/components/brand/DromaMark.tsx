import {
  COURSE_PATH,
  STEM_PATH,
  MARK_STROKE,
  MARK_VIEWBOX,
  NODE_RING,
  END_RING,
} from "@/lib/dromaGeometry";

interface DromaMarkProps {
  /** "color" renders the green endpoint; "mono" renders it in currentColor. */
  variant?: "color" | "mono";
  className?: string;
  /** Decorative by default; pass a title to expose it to screen readers. */
  title?: string;
}

/**
 * The Droma course mark — an abstract lowercase "d" drawn as a route.
 * Strokes inherit `currentColor`; the endpoint ring uses signal green
 * unless `variant="mono"`.
 */
export function DromaMark({ variant = "color", className, title }: DromaMarkProps) {
  return (
    <svg
      viewBox={`0 0 ${MARK_VIEWBOX} ${MARK_VIEWBOX}`}
      className={className}
      role={title ? "img" : undefined}
      aria-label={title}
      aria-hidden={title ? undefined : true}
      fill="none"
    >
      <path d={COURSE_PATH} stroke="currentColor" strokeWidth={MARK_STROKE} strokeLinecap="round" />
      <path d={STEM_PATH} stroke="currentColor" strokeWidth={MARK_STROKE} strokeLinecap="round" />
      <circle
        cx={NODE_RING.cx}
        cy={NODE_RING.cy}
        r={NODE_RING.r}
        stroke="currentColor"
        strokeWidth={NODE_RING.stroke}
      />
      <circle
        cx={END_RING.cx}
        cy={END_RING.cy}
        r={END_RING.r}
        stroke={variant === "color" ? "var(--green, #22C55E)" : "currentColor"}
        strokeWidth={END_RING.stroke}
      />
    </svg>
  );
}

/** The mark inside its deep-forest rounded-square tile (app-icon form). */
export function DromaTile({ className, title }: { className?: string; title?: string }) {
  const s = 0.66; // mark scale inside the tile
  const offset = (MARK_VIEWBOX * (1 - s)) / 2;
  return (
    <svg
      viewBox={`0 0 ${MARK_VIEWBOX} ${MARK_VIEWBOX}`}
      className={className}
      role={title ? "img" : undefined}
      aria-label={title}
      aria-hidden={title ? undefined : true}
      fill="none"
    >
      <rect width={MARK_VIEWBOX} height={MARK_VIEWBOX} rx={105} fill="#0E2A1F" />
      <g transform={`translate(${offset} ${offset}) scale(${s})`}>
        <path d={COURSE_PATH} stroke="#FFFFFF" strokeWidth={MARK_STROKE} strokeLinecap="round" />
        <path d={STEM_PATH} stroke="#FFFFFF" strokeWidth={MARK_STROKE} strokeLinecap="round" />
        <circle cx={NODE_RING.cx} cy={NODE_RING.cy} r={NODE_RING.r} stroke="#FFFFFF" strokeWidth={NODE_RING.stroke} />
        <circle cx={END_RING.cx} cy={END_RING.cy} r={END_RING.r} stroke="#22C55E" strokeWidth={END_RING.stroke} />
      </g>
    </svg>
  );
}
