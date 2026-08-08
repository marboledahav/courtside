"use client";

import { useEffect, useRef } from "react";
import { useReveal } from "@/lib/useSectionEffects";
import { getGsap } from "@/lib/gsap";
import { prefersReducedMotion } from "@/lib/useReducedMotion";
import styles from "./Marketplace.module.css";

const PATHWAYS = [
  {
    id: "play",
    label: "Play",
    copy: "Find someone nearby for a hit, match, practice, run, round, or pickup session.",
    detail: "Free · tonight 6:30",
  },
  {
    id: "learn",
    label: "Learn",
    copy: "Book coaches, trainers, and experienced athletes without joining a full program.",
    detail: "$40 / hr · private",
  },
  {
    id: "offer",
    label: "Offer",
    copy: "Turn your experience into accessible local sessions and training.",
    detail: "You set the price",
  },
] as const;

/**
 * "A marketplace for movement" — one continuous route threads a
 * participant, an expertise node, and a venue; the three pathways
 * annotate stations on that route.
 */
export function Marketplace() {
  const ref = useRef<HTMLElement>(null);
  const svgRef = useRef<SVGSVGElement>(null);

  useReveal(ref);

  // Draw the route + pop the nodes when the diagram enters the viewport.
  useEffect(() => {
    const root = ref.current;
    const svg = svgRef.current;
    if (!root || !svg) return;
    if (prefersReducedMotion()) return;

    const { gsap } = getGsap();
    const route = svg.querySelector<SVGPathElement>("[data-route]");
    const nodes = svg.querySelectorAll("[data-node]");
    if (!route) return;

    gsap.set(route, { strokeDasharray: 1, strokeDashoffset: 1 });
    gsap.set(nodes, { scale: 0, transformOrigin: "center", opacity: 0 });

    const tl = gsap.timeline({
      scrollTrigger: { trigger: svg, start: "top 78%" },
    });
    tl.to(route, { strokeDashoffset: 0, duration: 1.6, ease: "power2.inOut" }).to(
      nodes,
      { scale: 1, opacity: 1, duration: 0.5, ease: "back.out(2)", stagger: 0.09 },
      0.25
    );

    return () => {
      tl.scrollTrigger?.kill();
      tl.kill();
    };
  }, []);

  return (
    <section
      id="marketplace"
      ref={ref}
      className={`surface-white ${styles.section}`}
      data-nav-theme="light"
      aria-labelledby="marketplace-heading"
    >
      <div className="container">
        <header className={styles.header}>
          <p className="eyebrow" data-reveal>
            A marketplace for movement
          </p>
          <h2 id="marketplace-heading" className="display-lg" data-reveal>
            Play for free. Learn from someone stronger. Offer what you know.
          </h2>
          <p className="lede" data-reveal>
            One profile does all three — post a hit, book a lesson, or list
            your own sessions. A user is a user.
          </p>
        </header>

        <div className={styles.system}>
          <div className={styles.blocks}>
            {PATHWAYS.map((p) => (
              <article key={p.id} className={styles.block} data-reveal>
                <h3 className={styles.blockLabel}>{p.label}</h3>
                <p className={styles.blockCopy}>{p.copy}</p>
                <span className={styles.blockDetail}>
                  <i aria-hidden="true" />
                  {p.detail}
                </span>
              </article>
            ))}
          </div>

          {/* One route through participant → expertise → venue.
              Hidden below 700px (see the stylesheet) — the stacked
              blocks carry the same route language there. */}
          <svg
            ref={svgRef}
            className={styles.diagram}
            viewBox="0 0 1200 240"
            aria-hidden="true"
          >
            <path
              data-route
              className={styles.route}
              d="M 40 150
                 C 120 150, 140 96, 200 96
                 S 300 150, 380 150
                 C 480 150, 520 78, 600 78
                 C 680 78, 720 150, 820 150
                 C 900 150, 940 112, 1010 112
                 Q 1056 112, 1078 138"
              pathLength={1}
            />

            {/* PLAY — two participants */}
            <g data-node>
              <circle cx="40" cy="150" r="13" className={styles.nodeSolid} />
              <text x="40" y="192" className={styles.nodeLabel} textAnchor="middle">
                You
              </text>
            </g>
            <g data-node>
              <circle cx="200" cy="96" r="13" className={styles.nodeSolid} />
              <text x="200" y="64" className={styles.nodeLabel} textAnchor="middle">
                Player · 4.0
              </text>
            </g>

            {/* LEARN — expertise ring */}
            <g data-node>
              <circle cx="600" cy="78" r="15" className={styles.nodeRing} />
              <circle cx="600" cy="78" r="4.5" className={styles.nodeCore} />
              <text x="600" y="42" className={styles.nodeLabel} textAnchor="middle">
                Coach · $40
              </text>
            </g>

            {/* OFFER — your expertise radiating */}
            <g data-node>
              <circle cx="820" cy="150" r="15" className={styles.nodeRing} />
              <circle cx="820" cy="150" r="4.5" className={styles.nodeCore} />
              <text x="820" y="196" className={styles.nodeLabel} textAnchor="middle">
                Your sessions
              </text>
              <circle cx="852" cy="120" r="5" className={styles.nodeMini} />
              <circle cx="860" cy="164" r="5" className={styles.nodeMini} />
              <circle cx="796" cy="112" r="5" className={styles.nodeMini} />
            </g>

            {/* Destination venue */}
            <g data-node>
              <circle cx="1092" cy="146" r="15" className={styles.nodeGreen} />
              <text x="1092" y="192" className={styles.nodeLabel} textAnchor="middle">
                Court · 0.8 mi
              </text>
            </g>
          </svg>
        </div>
      </div>
    </section>
  );
}
