"use client";

import { useEffect, useRef, useState } from "react";
import { PhoneFrame } from "@/components/ui/PhoneFrame";
import { MapScreen, ComposerScreen, MatchScreen, ConfirmScreen } from "@/components/ui/screens";
import { useReveal } from "@/lib/useSectionEffects";
import { track } from "@/lib/analytics";
import styles from "./HowItWorks.module.css";

const MAP_LABEL =
  "Droma app screen: the map of your area with player avatars, a coach, a court, and an open session. Jordan M.'s avatar is tapped and their profile sheet slides up with a request-to-play button";

const CHAPTERS = [
  {
    id: "post",
    kicker: "01",
    title: "Post when you can play",
    copy: "Pick your time, level, and area — for a hit, a match, or a lesson you're offering. One profile does both.",
    screenLabel:
      "Droma app screen: posting availability — tennis singles, tonight 6 to 8, level 3.5 to 4.5, Riverside Courts area",
  },
  {
    id: "match",
    kicker: "02",
    title: "Find the fit",
    copy: "Droma matches people by availability, distance, level, and intent.",
    screenLabel:
      "Droma app screen: match list with Jordan M., a strong fit at level 4.0, 0.9 miles away, both free 6:30 to 8",
  },
  {
    id: "play",
    kicker: "03",
    title: "Confirm and go",
    copy: "Choose the suggested time and court, confirm the session, and show up.",
    screenLabel:
      "Droma app screen: confirmed tennis session with Jordan M., Tuesday 6:30 PM at Riverside Park Court 3, added to schedule",
  },
] as const;

const SCREENS = [ComposerScreen, MatchScreen, ConfirmScreen];

export function HowItWorks() {
  const ref = useRef<HTMLElement>(null);
  const listRef = useRef<HTMLDivElement>(null);
  // −1 = the map intro state (the phone shows the live map before step 1)
  const [active, setActive] = useState(-1);

  useReveal(ref);

  // Deterministic chapter activation: the active step is the last one
  // whose copy sits above the viewport middle; before step 1 the phone
  // shows the live-map intro (−1).
  useEffect(() => {
    const items = listRef.current?.querySelectorAll<HTMLElement>("[data-chapter]");
    if (!items?.length) return;
    let raf = 0;
    let last = -2;

    const compute = () => {
      raf = 0;
      const mid = window.innerHeight * 0.55;
      let idx = -1;
      items.forEach((el, i) => {
        // Measure the chapter's title, not the padded block, so the
        // step flips exactly when its copy reaches the reader.
        const probe = el.querySelector("h3") ?? el;
        if (probe.getBoundingClientRect().top < mid) idx = i;
      });
      if (idx !== last) {
        last = idx;
        setActive(idx);
        if (idx >= 0) track("chapter_change", { chapter: CHAPTERS[idx].id });
      }
    };
    const onScroll = () => {
      if (!raf) raf = requestAnimationFrame(compute);
    };
    compute();
    window.addEventListener("scroll", onScroll, { passive: true });
    window.addEventListener("resize", onScroll);
    return () => {
      window.removeEventListener("scroll", onScroll);
      window.removeEventListener("resize", onScroll);
      cancelAnimationFrame(raf);
    };
  }, []);

  return (
    <section
      id="how-it-works"
      ref={ref}
      className={`surface-white ${styles.how}`}
      data-nav-theme="light"
      aria-labelledby="how-heading"
    >
      <div className="container">
        <header className={styles.header}>
          <p className="eyebrow" data-reveal>
            How it works
          </p>
          <h2 id="how-heading" className="display-lg" data-reveal>
            Post. Match. Play.
          </h2>
          <p className="lede" data-reveal>
            Droma opens on the live map of your area — every step starts there.
          </p>
        </header>

        {/* On small screens the map phone leads the section */}
        <div className={styles.mobileMapPhone} data-reveal>
          <PhoneFrame label={MAP_LABEL}>
            <MapScreen />
          </PhoneFrame>
        </div>

        <div className={styles.grid}>
          <div className={styles.chapters} ref={listRef}>
            {/* route spine that fills with scroll */}
            <div className={styles.spine} aria-hidden="true">
              <span
                className={styles.spineFill}
                style={{
                  height: `${(Math.max(0, active) / (CHAPTERS.length - 1)) * 100}%`,
                }}
              />
            </div>

            {CHAPTERS.map((c, i) => {
              const Screen = SCREENS[i];
              return (
                <article
                  key={c.id}
                  data-chapter={i}
                  className={`${styles.chapter} ${i === active ? styles.chapterActive : ""}`}
                >
                  <span className={styles.chapterNode} aria-hidden="true" />
                  <p className={styles.kicker}>{c.kicker}</p>
                  <h3 className={`display-md ${styles.chapterTitle}`}>{c.title}</h3>
                  <p className={`lede ${styles.chapterCopy}`}>{c.copy}</p>
                  {/* phone appears inline on small screens */}
                  <div className={styles.inlinePhone}>
                    <PhoneFrame label={c.screenLabel}>
                      <Screen />
                    </PhoneFrame>
                  </div>
                </article>
              );
            })}
          </div>

          <div className={styles.stage}>
            <div className={styles.stageSticky}>
              <div className={styles.phoneStack}>
                <div
                  className={`${styles.phoneLayer} ${active === -1 ? styles.phoneLayerActive : ""}`}
                  aria-hidden={active !== -1}
                >
                  <PhoneFrame label={MAP_LABEL}>
                    <MapScreen />
                  </PhoneFrame>
                </div>
                {CHAPTERS.map((c, i) => {
                  const Screen = SCREENS[i];
                  return (
                    <div
                      key={c.id}
                      className={`${styles.phoneLayer} ${i === active ? styles.phoneLayerActive : ""}`}
                      aria-hidden={i !== active}
                    >
                      <PhoneFrame label={c.screenLabel}>
                        <Screen />
                      </PhoneFrame>
                    </div>
                  );
                })}
              </div>
              <div className={styles.stageDots} role="tablist" aria-label="How it works steps">
                {CHAPTERS.map((c, i) => (
                  <button
                    key={c.id}
                    role="tab"
                    aria-selected={i === active}
                    aria-label={`Step ${i + 1}: ${c.title}`}
                    className={`${styles.stageDot} ${i === active ? styles.stageDotActive : ""}`}
                    onClick={() => {
                      listRef.current
                        ?.querySelectorAll<HTMLElement>("[data-chapter]")
                        [i]?.scrollIntoView({ behavior: "smooth", block: "center" });
                    }}
                  />
                ))}
              </div>
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
