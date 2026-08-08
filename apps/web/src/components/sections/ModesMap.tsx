"use client";

import { useRef, useState } from "react";
import { useReveal } from "@/lib/useSectionEffects";
import { useMediaQuery } from "@/lib/useReducedMotion";
import { track } from "@/lib/analytics";
import styles from "./ModesMap.module.css";

type Mode = "players" | "coaches" | "sessions" | "courts";

const MODES: { id: Mode; label: string }[] = [
  { id: "players", label: "Players" },
  { id: "coaches", label: "Coaches" },
  { id: "sessions", label: "Sessions" },
  { id: "courts", label: "Courts" },
];

interface MapNode {
  id: string;
  x: number; // % of field width
  y: number; // % of field height
  title: string;
  meta?: string;
  kind: "player" | "coach" | "session" | "court";
  modes: Mode[];
  /** Dropped on narrow fields, where the pills would crowd "You". */
  hideNarrow?: boolean;
}

const NODES: MapNode[] = [
  { id: "p1", x: 24, y: 30, title: "Alex · 4.0", meta: "Tonight", kind: "player", modes: ["players", "sessions"] },
  { id: "p2", x: 72, y: 22, title: "Sam · 3.5", meta: "Weekend", kind: "player", modes: ["players"] },
  { id: "p3", x: 82, y: 60, title: "Ivy · 4.5", meta: "Mornings", kind: "player", modes: ["players"] },
  { id: "p4", x: 12, y: 62, title: "Noah · 4.0", meta: "Lunch hits", kind: "player", modes: ["players"], hideNarrow: true },
  { id: "c1", x: 32, y: 74, title: "Coach Dan", meta: "$40 · private", kind: "coach", modes: ["coaches"] },
  { id: "c2", x: 63, y: 38, title: "Coach Mia", meta: "Serve clinic Sat", kind: "coach", modes: ["coaches", "sessions"] },
  { id: "c3", x: 18, y: 20, title: "Leo · hitting partner", meta: "$25 · paid practice", kind: "coach", modes: ["coaches"], hideNarrow: true },
  { id: "s1", x: 18, y: 46, title: "Open rally · Free", meta: "6:30 PM", kind: "session", modes: ["sessions"] },
  { id: "s2", x: 56, y: 76, title: "Doubles · needs 1", meta: "Tomorrow 9 AM", kind: "session", modes: ["sessions"] },
  { id: "v1", x: 42, y: 16, title: "Riverside Park", meta: "4 courts · lights", kind: "court", modes: ["courts"] },
  { id: "v2", x: 76, y: 80, title: "Hilltop Courts", meta: "2 courts · quiet AM", kind: "court", modes: ["courts"] },
  { id: "v3", x: 10, y: 84, title: "Eastside Rec", meta: "Indoor · books out", kind: "court", modes: ["courts"] },
];

const YOU = { x: 47, y: 55 };

/** Route target per mode (the node the route line resolves to). */
const FEATURED: Record<Mode, string> = {
  players: "p1",
  coaches: "c1",
  sessions: "s1",
  courts: "v1",
};

const PANEL: Record<Mode, { title: string; copy: string; row: { a: string; b: string; badge: string } }> = {
  players: {
    title: "Compatible people nearby",
    copy: "Level, availability, and distance up front—so a first hit feels easy, not random.",
    row: { a: "Alex R.", b: "4.0 · 0.7 mi · free tonight", badge: "Strong fit" },
  },
  coaches: {
    title: "Lessons, training, and paid practice",
    copy: "Book coaches, trainers, and stronger practice partners without joining a full program.",
    row: { a: "Coach Dan", b: "$40 / hr · next opening Thu", badge: "Top rated" },
  },
  sessions: {
    title: "Open activity, ready to join",
    copy: "Free sessions and open requests with a time and a place already attached.",
    row: { a: "Open rally", b: "Free · tonight 6:30 · 3 going", badge: "Join" },
  },
  courts: {
    title: "Places to play, with real details",
    copy: "Lights, surfaces, access, and quiet hours for every venue around you.",
    row: { a: "Riverside Park", b: "4 courts · lights · free after 6", badge: "0.8 mi" },
  },
};

export function ModesMap() {
  const ref = useRef<HTMLElement>(null);
  const tabsRef = useRef<HTMLDivElement>(null);
  const [mode, setMode] = useState<Mode>("players");
  /// Node pills are laid out in percentages but have a fixed pixel
  /// width, so on a narrow field the outer ones would hang off the
  /// edges. Pull every node toward the centre instead of clipping.
  const narrow = useMediaQuery("(max-width: 700px)");
  const fit = (n: MapNode) => ({
    x: narrow ? 50 + (n.x - 50) * 0.56 : n.x,
    y: narrow ? 50 + (n.y - 50) * 1.12 : n.y,
  });

  useReveal(ref);

  const featured = NODES.find((n) => n.id === FEATURED[mode])!;

  const selectMode = (m: Mode) => {
    setMode(m);
    track("mode_change", { mode: m });
  };

  // Roving-tabindex arrow-key support.
  const onTabKey = (e: React.KeyboardEvent, idx: number) => {
    const dir = e.key === "ArrowRight" ? 1 : e.key === "ArrowLeft" ? -1 : 0;
    if (!dir) return;
    e.preventDefault();
    const next = (idx + dir + MODES.length) % MODES.length;
    selectMode(MODES[next].id);
    tabsRef.current?.querySelectorAll("button")[next]?.focus();
  };

  return (
    <section
      id="map"
      ref={ref}
      className={`surface-white ${styles.section}`}
      data-nav-theme="light"
      aria-labelledby="map-heading"
    >
      <div className="container">
        <header className={styles.header}>
          <p className="eyebrow" data-reveal>
            One system
          </p>
          <h2 id="map-heading" className="display-lg" data-reveal>
            One map. Every way to play.
          </h2>
          <p className="lede" data-reveal>
            Find a free session, book expertise, offer what you know, or discover
            a place to play.
          </p>
        </header>

        <div className={styles.demo} data-reveal>
          <div
            className={styles.tabs}
            role="tablist"
            aria-label="Map modes"
            ref={tabsRef}
          >
            {MODES.map((m, i) => (
              <button
                key={m.id}
                role="tab"
                id={`mode-tab-${m.id}`}
                aria-selected={mode === m.id}
                aria-controls="mode-panel"
                tabIndex={mode === m.id ? 0 : -1}
                className={`${styles.tab} ${mode === m.id ? styles.tabActive : ""}`}
                onClick={() => selectMode(m.id)}
                onKeyDown={(e) => onTabKey(e, i)}
              >
                {m.label}
              </button>
            ))}
          </div>

          <div
            id="mode-panel"
            role="tabpanel"
            aria-labelledby={`mode-tab-${mode}`}
            className={styles.panel}
          >
            <div className={styles.field}>
              <FieldLinework />

              {/* route from You to the featured node */}
              <svg className={styles.routeLayer} viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">
                <path
                  key={`${mode}-${narrow}`}
                  className={styles.routePath}
                  d={routePath(YOU, fit(featured))}
                  pathLength={1}
                />
              </svg>

              <span className={styles.youNode} style={pos(YOU.x, YOU.y)}>
                <span className={styles.youPulse} aria-hidden="true" />
                You
              </span>

              {NODES.map((n) => {
                const visible = n.modes.includes(mode) && !(narrow && n.hideNarrow);
                const isFeatured = visible && n.id === FEATURED[mode];
                const p = fit(n);
                return (
                  <span
                    key={n.id}
                    className={[
                      styles.node,
                      styles[`kind_${n.kind}`],
                      visible ? styles.nodeVisible : "",
                      isFeatured ? styles.nodeFeatured : "",
                    ].join(" ")}
                    style={pos(p.x, p.y)}
                    aria-hidden={!visible}
                  >
                    <i className={styles.nodeDot} aria-hidden="true" />
                    <span className={styles.nodeText}>
                      {n.title}
                      {n.meta ? <em>{n.meta}</em> : null}
                    </span>
                  </span>
                );
              })}
            </div>

            <aside className={styles.info}>
              <h3 className={styles.infoTitle}>{PANEL[mode].title}</h3>
              <p className={styles.infoCopy}>{PANEL[mode].copy}</p>
              <div className={styles.infoRow}>
                <span className={styles.infoAvatar} data-kind={mode} aria-hidden="true" />
                <span className={styles.infoRowBody}>
                  <strong>{PANEL[mode].row.a}</strong>
                  <span>{PANEL[mode].row.b}</span>
                </span>
                <span className={styles.infoBadge}>{PANEL[mode].row.badge}</span>
              </div>
              <p className={styles.infoNote}>
                Live in the app — this is a preview with example activity.
              </p>
            </aside>
          </div>
        </div>
      </div>
    </section>
  );
}

function pos(x: number, y: number) {
  return { left: `${x}%`, top: `${y}%` };
}

/** Gentle two-bend route between two field points. */
function routePath(a: { x: number; y: number }, b: { x: number; y: number }) {
  const midX = (a.x + b.x) / 2;
  return `M ${a.x} ${a.y} C ${midX} ${a.y}, ${midX} ${b.y}, ${b.x} ${b.y}`;
}

/** Abstract cool-gray venue linework — deliberately not a real map. */
function FieldLinework() {
  return (
    <svg className={styles.linework} viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">
      <g stroke="#dfe4ec" strokeWidth="0.35" fill="none">
        <path d="M -2 24 H 102" />
        <path d="M -2 78 H 70 Q 76 78 76 72 V -2" />
        <path d="M 30 102 V 40 Q 30 34 36 34 H 102" />
        <path d="M -2 52 H 18 Q 24 52 24 58 V 102" />
        <path d="M 56 -2 V 12 Q 56 18 62 18 H 102" />
      </g>
      <g stroke="#d4dae4" strokeWidth="0.5" fill="none">
        <rect x="38" y="44" width="16" height="24" rx="2.5" />
        <path d="M 38 56 H 54" />
        <path d="M 42 44 V 68 M 50 44 V 68" opacity="0.6" />
      </g>
      <g fill="#d4dae4">
        {Array.from({ length: 6 }).map((_, r) =>
          Array.from({ length: 10 }).map((_, c) => (
            <circle key={`${r}-${c}`} cx={4 + c * 10.4} cy={6 + r * 17} r="0.28" />
          ))
        )}
      </g>
    </svg>
  );
}
