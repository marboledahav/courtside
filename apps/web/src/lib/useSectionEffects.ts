"use client";

import { useEffect, type RefObject } from "react";
import { getGsap } from "./gsap";
import { prefersReducedMotion } from "./useReducedMotion";

interface ProgressOptions {
  /** ScrollTrigger start/end (defaults track the whole element). */
  start?: string;
  end?: string;
  onProgress: (t: number) => void;
}

/**
 * Streams a section's scroll progress (0→1) into a callback via
 * ScrollTrigger. Under reduced motion the callback fires once with 1
 * so dependent visuals settle in their final state.
 */
export function useSectionProgress(
  ref: RefObject<HTMLElement | null>,
  { start = "top bottom", end = "bottom top", onProgress }: ProgressOptions
) {
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    if (prefersReducedMotion()) {
      onProgress(1);
      return;
    }
    const { ScrollTrigger } = getGsap();
    const st = ScrollTrigger.create({
      trigger: el,
      start,
      end,
      onUpdate: (self) => onProgress(self.progress),
    });
    onProgress(st.progress);
    return () => st.kill();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
}

/**
 * Fade-and-rise reveal for elements matching `selector` inside the ref,
 * staggered, triggered as each enters the viewport. No-op under reduced
 * motion (elements just stay visible).
 */
export function useReveal(
  ref: RefObject<HTMLElement | null>,
  selector = "[data-reveal]",
  options?: { y?: number; once?: boolean }
) {
  useEffect(() => {
    const root = ref.current;
    if (!root || prefersReducedMotion()) return;
    const { gsap } = getGsap();
    const els = Array.from(root.querySelectorAll<HTMLElement>(selector));
    if (!els.length) return;
    const tweens = els.map((el, i) =>
      gsap.fromTo(
        el,
        { autoAlpha: 0, y: options?.y ?? 28 },
        {
          autoAlpha: 1,
          y: 0,
          duration: 0.9,
          ease: "power3.out",
          delay: (i % 4) * 0.08,
          scrollTrigger: {
            trigger: el,
            start: "top 88%",
            toggleActions: "play none none none",
          },
        }
      )
    );
    return () => {
      tweens.forEach((t) => {
        t.scrollTrigger?.kill();
        t.kill();
      });
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
}
