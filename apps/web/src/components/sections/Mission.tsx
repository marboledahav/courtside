"use client";

import { useEffect, useRef } from "react";
import { useReveal } from "@/lib/useSectionEffects";
import { getGsap } from "@/lib/gsap";
import { prefersReducedMotion } from "@/lib/useReducedMotion";
import styles from "./Mission.module.css";

export function Mission() {
  const ref = useRef<HTMLElement>(null);

  useReveal(ref);

  // A single quiet route drawing through the composition.
  useEffect(() => {
    const path = ref.current?.querySelector<SVGPathElement>("[data-route]");
    if (!path || prefersReducedMotion()) return;
    const { gsap } = getGsap();
    gsap.set(path, { strokeDasharray: 1, strokeDashoffset: 1 });
    const tween = gsap.to(path, {
      strokeDashoffset: 0,
      ease: "none",
      scrollTrigger: {
        trigger: ref.current,
        start: "top 75%",
        end: "bottom 55%",
        scrub: 0.6,
      },
    });
    return () => {
      tween.scrollTrigger?.kill();
      tween.kill();
    };
  }, []);

  return (
    <section
      id="mission"
      ref={ref}
      className={`surface-white ${styles.section}`}
      data-nav-theme="light"
      aria-labelledby="mission-heading"
    >
      <svg
        className={styles.route}
        viewBox="0 0 1440 900"
        preserveAspectRatio="xMidYMid slice"
        aria-hidden="true"
      >
        <path
          data-route
          pathLength={1}
          d="M -40 690 C 240 660, 340 760, 560 730 S 900 560, 1080 600 Q 1210 630, 1264 566"
          fill="none"
          stroke="var(--hairline)"
          strokeWidth="2"
        />
        <circle cx="1284" cy="546" r="9" fill="none" stroke="var(--green)" strokeWidth="5" opacity="0.9" />
      </svg>

      <div className={`container ${styles.inner}`}>
        <p className="eyebrow" data-reveal>
          Mission
        </p>
        <h2 id="mission-heading" className={`display-xl ${styles.heading}`} data-reveal>
          Sport should not depend on knowing the right people.
        </h2>
        <p className={`lede ${styles.lede}`} data-reveal>
          Too much participation depends on private networks, expensive
          programs, existing groups, and endless coordination. Droma makes
          local people, places, and expertise easier to access.
        </p>
        <p className={styles.tagline} data-reveal>
          No followers. No feed. Just people getting active.
        </p>
      </div>
    </section>
  );
}
