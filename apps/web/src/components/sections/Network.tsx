"use client";

import { useRef } from "react";
import { sceneState } from "@/lib/scrollState";
import { useSectionProgress, useReveal } from "@/lib/useSectionEffects";
import styles from "./Network.module.css";

/**
 * "The invisible network" — the hero mark opens into a field of local
 * activity nodes. The visual lives in the shared canvas; this section
 * provides the scroll runway, the copy, and a static fallback.
 */
export function Network() {
  const ref = useRef<HTMLElement>(null);

  useSectionProgress(ref, {
    start: "top 80%",
    end: "bottom bottom",
    onProgress: (t) => {
      sceneState.networkT = t;
      if (t > 0 && t < 1) sceneState.phase = "network";
    },
  });

  // Exit fade: as the pinned viewport scrolls away, the field dissolves
  // before the next section's content can collide with it.
  useSectionProgress(ref, {
    start: "bottom 96%",
    end: "bottom 45%",
    onProgress: (t) => {
      sceneState.networkOut = t;
    },
  });

  useReveal(ref);

  return (
    <section
      id="product"
      ref={ref}
      className={`on-canvas ${styles.network}`}
      data-nav-theme="dark"
      data-canvas="on"
      aria-labelledby="network-heading"
    >
      <div className={styles.sticky}>
        <div className={`container ${styles.inner}`}>
          <div className={styles.copy}>
            <p className="eyebrow" style={{ color: "var(--white-45)" }} data-reveal>
              The invisible network
            </p>
            <h2 id="network-heading" className={`display-lg ${styles.heading}`} data-reveal>
              Your city is already full of people ready to play.
            </h2>
            <p className={`lede ${styles.lede}`} data-reveal>
              The network already exists. Droma makes it visible.
            </p>
          </div>

          {/* Fallback node field for no-WebGL environments */}
          <div className={styles.fallbackField} aria-hidden="true">
            {FALLBACK_NODES.map((n) => (
              <span
                key={n.label}
                className={`${styles.fallbackNode} ${n.kind === "session" ? styles.fallbackNodeGreen : ""}`}
                style={{ left: `${n.x}%`, top: `${n.y}%` }}
              >
                {n.label}
              </span>
            ))}
          </div>
        </div>
      </div>
    </section>
  );
}

const FALLBACK_NODES = [
  { label: "Player · 4.0 · Available tonight", x: 12, y: 38, kind: "player" },
  { label: "Coach · Private session · Tomorrow", x: 58, y: 26, kind: "coach" },
  { label: "Court · Lights · 0.8 mi", x: 30, y: 66, kind: "court" },
  { label: "Open session · Free · 6:30 PM", x: 66, y: 58, kind: "session" },
] as const;
