"use client";

import { useRef, useState } from "react";
import { sceneState } from "@/lib/scrollState";
import { useSectionProgress } from "@/lib/useSectionEffects";
import { useReducedMotion } from "@/lib/useReducedMotion";
import { SPORTS, sportIndexAt } from "@/lib/sports";
import styles from "./MultiSport.module.css";

/**
 * The multi-sport moment. The shared canvas morphs court/field linework
 * behind this section; the DOM contributes the headline, the rotating
 * sport name, and the progress rail.
 */
export function MultiSport() {
  const ref = useRef<HTMLElement>(null);
  const [scrollIndex, setIndex] = useState(0);
  const reduced = useReducedMotion();
  // Under reduced motion the section is static — lead with the launch sport.
  const index = reduced ? 0 : scrollIndex;

  useSectionProgress(ref, {
    start: "top 60%",
    end: "bottom bottom",
    onProgress: (t) => {
      sceneState.sportT = t;
      if (t > 0 && t < 1) sceneState.phase = "sport";
      const i = sportIndexAt(t);
      // setState only on change — cheap even at scroll speed.
      setIndex((prev) => (prev === i ? prev : i));
    },
  });

  return (
    <section
      ref={ref}
      className={`on-canvas ${styles.section}`}
      data-nav-theme="dark"
      data-canvas="on"
      aria-labelledby="multisport-heading"
    >
      <div className={styles.sticky}>
        <div className={`container ${styles.inner}`}>
          <header className={styles.header}>
            <p className="eyebrow" style={{ color: "var(--white-45)" }}>
              Built for sport
            </p>
            <h2 id="multisport-heading" className={`display-md ${styles.heading}`}>
              Beginning with tennis. Designed for every way people move.
            </h2>
          </header>

          <div className={styles.stage} aria-live="polite">
            <p key={SPORTS[index].id} className={`display-xl ${styles.sportName}`}>
              {SPORTS[index].name}
            </p>
          </div>

          <footer className={styles.rail} aria-hidden="true">
            <span className={`tnum ${styles.railCount}`}>
              {String(index + 1).padStart(2, "0")} / {String(SPORTS.length).padStart(2, "0")}
            </span>
            <span className={styles.railTrack}>
              {SPORTS.map((s, i) => (
                <i key={s.id} className={i === index ? styles.railDotActive : styles.railDot} />
              ))}
            </span>
            <span className={styles.railNote}>and every way people move</span>
          </footer>
        </div>
      </div>
    </section>
  );
}
