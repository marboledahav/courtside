"use client";

import { useEffect, useRef } from "react";
import { DromaMark } from "@/components/brand/DromaMark";
import { useReveal } from "@/lib/useSectionEffects";
import { getGsap } from "@/lib/gsap";
import { prefersReducedMotion } from "@/lib/useReducedMotion";
import styles from "./Passport.module.css";

const STATS = [
  { value: 24, suffix: "", label: "Sessions" },
  { value: 41, suffix: "h", label: "Active" },
  { value: 9, suffix: "", label: "Places" },
  { value: 17, suffix: "", label: "Connections" },
];

export function Passport() {
  const ref = useRef<HTMLElement>(null);
  const cardRef = useRef<HTMLDivElement>(null);

  useReveal(ref);

  // Pointer tilt — desktop pointers only, never under reduced motion.
  useEffect(() => {
    const card = cardRef.current;
    if (!card || prefersReducedMotion()) return;
    if (!window.matchMedia("(pointer: fine)").matches) return;

    let raf = 0;
    let targetRX = 0;
    let targetRY = 0;
    let rx = 0;
    let ry = 0;

    const loop = () => {
      rx += (targetRX - rx) * 0.09;
      ry += (targetRY - ry) * 0.09;
      card.style.transform = `perspective(1100px) rotateX(${rx.toFixed(3)}deg) rotateY(${ry.toFixed(3)}deg)`;
      card.style.setProperty("--sheen-x", `${50 + ry * 4.2}%`);
      card.style.setProperty("--sheen-y", `${50 - rx * 4.2}%`);
      if (Math.abs(targetRX - rx) > 0.01 || Math.abs(targetRY - ry) > 0.01) {
        raf = requestAnimationFrame(loop);
      } else {
        raf = 0;
      }
    };

    const kick = () => {
      if (!raf) raf = requestAnimationFrame(loop);
    };

    const onMove = (e: PointerEvent) => {
      const r = card.getBoundingClientRect();
      const nx = (e.clientX - r.left) / r.width - 0.5;
      const ny = (e.clientY - r.top) / r.height - 0.5;
      targetRY = nx * 10;
      targetRX = -ny * 8;
      kick();
    };
    const onLeave = () => {
      targetRX = 0;
      targetRY = 0;
      kick();
    };

    card.addEventListener("pointermove", onMove);
    card.addEventListener("pointerleave", onLeave);
    return () => {
      card.removeEventListener("pointermove", onMove);
      card.removeEventListener("pointerleave", onLeave);
      cancelAnimationFrame(raf);
    };
  }, []);

  // Count-up on first reveal.
  useEffect(() => {
    const root = ref.current;
    if (!root || prefersReducedMotion()) return;
    const { gsap } = getGsap();
    const els = root.querySelectorAll<HTMLElement>("[data-count]");
    const tweens = Array.from(els).map((el) => {
      const end = Number(el.dataset.count);
      const proxy = { v: 0 };
      return gsap.to(proxy, {
        v: end,
        duration: 1.6,
        ease: "power2.out",
        scrollTrigger: { trigger: el, start: "top 85%" },
        onUpdate: () => {
          el.textContent = String(Math.round(proxy.v));
        },
      });
    });
    return () =>
      tweens.forEach((t) => {
        t.scrollTrigger?.kill();
        t.kill();
      });
  }, []);

  return (
    <section
      id="passport"
      ref={ref}
      className={`surface-forest ${styles.section}`}
      data-nav-theme="dark"
      aria-labelledby="passport-heading"
    >
      <div className={`container ${styles.inner}`}>
        <div className={styles.copy}>
          <p className="eyebrow" style={{ color: "var(--white-45)" }} data-reveal>
            Droma Passport
          </p>
          <h2 id="passport-heading" className={`display-lg ${styles.heading}`} data-reveal>
            Every session becomes part of your story.
          </h2>
          <p className={`lede ${styles.lede}`} data-reveal>
            Track the time you have spent active, the places you have played,
            and the people you have met.
          </p>
          <p className={styles.note} data-reveal>
            Not a feed. A record of showing up.
          </p>
        </div>

        <div className={styles.stage} data-reveal>
          <div
            ref={cardRef}
            className={styles.card}
            role="img"
            aria-label="Droma Passport card: 24 sessions, 41 hours active, 9 places played, 17 people connected"
          >
            <div className={styles.cardSheen} aria-hidden="true" />

            <svg className={styles.cardMotif} viewBox="0 0 640 400" aria-hidden="true">
              <g fill="none" stroke="rgba(255,255,255,0.13)" strokeWidth="1.2">
                <path d="M -20 300 C 80 260, 150 340, 250 300 S 430 210, 520 250 S 640 300, 700 280" />
                <path d="M -20 340 C 120 320, 220 380, 340 344 S 560 300, 700 330" opacity="0.6" />
                <circle cx="250" cy="300" r="5" />
                <circle cx="520" cy="250" r="5" />
              </g>
              <circle cx="340" cy="344" r="6" fill="none" stroke="rgba(34,197,94,0.8)" strokeWidth="3" />
            </svg>

            <header className={styles.cardHead} aria-hidden="true">
              <span className={styles.cardBrand}>
                <DromaMark variant="color" className={styles.cardMark} />
                <span className={styles.cardBrandText}>droma passport</span>
              </span>
              <span className={styles.cardSeason}>Season 01</span>
            </header>

            <div className={styles.statGrid} aria-hidden="true">
              {STATS.map((s) => (
                <div key={s.label} className={styles.stat}>
                  <span className={`tnum ${styles.statValue}`}>
                    <span data-count={s.value}>{s.value}</span>
                    {s.suffix}
                  </span>
                  <span className={styles.statLabel}>{s.label}</span>
                </div>
              ))}
            </div>

            <footer className={styles.cardFoot} aria-hidden="true">
              <span className={styles.cardMember}>Member · 0001</span>
              <span className={styles.cardTicks}>
                {Array.from({ length: 24 }).map((_, i) => (
                  <i key={i} style={{ height: `${6 + ((i * 7) % 11)}px` }} />
                ))}
              </span>
              <span className={styles.cardHome}>Tennis · Pickleball · Running</span>
            </footer>
          </div>
        </div>
      </div>
    </section>
  );
}
