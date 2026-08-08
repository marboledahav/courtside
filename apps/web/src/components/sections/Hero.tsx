"use client";

import { useRef } from "react";
import { sceneState } from "@/lib/scrollState";
import { useSectionProgress } from "@/lib/useSectionEffects";
import { track } from "@/lib/analytics";
import { DromaMark } from "@/components/brand/DromaMark";
import styles from "./Hero.module.css";

export function Hero() {
  const ref = useRef<HTMLElement>(null);

  useSectionProgress(ref, {
    start: "top top",
    end: "bottom top",
    onProgress: (t) => {
      sceneState.heroT = t;
      if (t < 1) sceneState.phase = "hero";
    },
  });

  return (
    <section
      id="top"
      ref={ref}
      className={`on-canvas ${styles.hero}`}
      data-nav-theme="dark"
      data-canvas="on"
      aria-labelledby="hero-heading"
    >
      <div className={styles.sticky}>
        {/* Static fallback mark — shown only when WebGL is unavailable */}
        <div className={styles.fallbackMark} aria-hidden="true">
          <DromaMark />
        </div>

        <div className={`container ${styles.inner}`}>
          <div className={styles.copy}>
            <p className={styles.launchNote} data-hero-stagger>
              <span className={styles.launchDot} aria-hidden="true" />
              Launching with tennis. Built for sport.
            </p>
            <h1 id="hero-heading" className={`display-xl ${styles.heading}`} data-hero-stagger>
              Find your next session.
            </h1>
            <p className={`lede ${styles.lede}`} data-hero-stagger>
              Droma makes nearby players, coaches, courts, and open sessions
              visible—so getting active takes minutes, not endless coordination.
            </p>
            <div className={styles.ctas} data-hero-stagger>
              <a
                href="#join"
                className="btn btn-primary-light"
                onClick={() => track("cta_join_click", { placement: "hero" })}
              >
                Join early access
              </a>
              <a
                href="#how-it-works"
                className="btn btn-ghost-light"
                onClick={() => track("cta_how_click", { placement: "hero" })}
              >
                See how it works
              </a>
            </div>
          </div>
        </div>

        <div className={styles.scrollCue} aria-hidden="true">
          <span className={styles.scrollCueLabel}>Scroll</span>
          <span className={styles.scrollCueTrack}>
            <span className={styles.scrollCueDot} />
          </span>
        </div>
      </div>
    </section>
  );
}
