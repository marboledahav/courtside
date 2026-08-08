"use client";

import { useRef } from "react";
import { sceneState } from "@/lib/scrollState";
import { useSectionProgress, useReveal } from "@/lib/useSectionEffects";
import { WaitlistForm } from "@/components/WaitlistForm";
import { SPORTS } from "@/lib/sports";
import styles from "./FinalCta.module.css";

export function FinalCta() {
  const ref = useRef<HTMLElement>(null);

  useSectionProgress(ref, {
    start: "top 90%",
    end: "bottom bottom",
    onProgress: (t) => {
      sceneState.finaleT = t;
      if (t > 0) sceneState.phase = "finale";
    },
  });

  useReveal(ref);

  return (
    <section
      id="join"
      ref={ref}
      className={`on-canvas ${styles.section}`}
      data-nav-theme="dark"
      data-canvas="on"
      aria-labelledby="join-heading"
    >
      <div className={styles.sticky}>
        <div className={`container ${styles.inner}`}>
          <div className={styles.copy}>
            <h2 id="join-heading" className={`display-lg ${styles.heading}`} data-reveal>
              Your next session is already out there.
            </h2>
            <p className={`lede ${styles.lede}`} data-reveal>
              Droma is where play begins.
            </p>
            <p className={styles.sportsLine} data-reveal>
              {SPORTS.map((s) => s.name).join(" · ")} · and more
            </p>
          </div>

          <div className={styles.formWrap} data-reveal>
            <WaitlistForm />
          </div>
        </div>
      </div>
    </section>
  );
}
