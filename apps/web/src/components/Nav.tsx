"use client";

import { useEffect, useRef, useState } from "react";
import { DromaWordmark } from "@/components/brand/DromaWordmark";
import { track } from "@/lib/analytics";
import styles from "./Nav.module.css";

const LINKS = [
  { href: "#product", label: "Product" },
  { href: "#how-it-works", label: "How it works" },
  { href: "#marketplace", label: "Marketplace" },
  { href: "#mission", label: "Mission" },
];

/**
 * Floating navigation. Watches [data-nav-theme] sections to switch
 * between light-on-dark and dark-on-light treatments, and gains a
 * translucent glass backing once the page scrolls.
 */
export function Nav() {
  const [scrolled, setScrolled] = useState(false);
  const [theme, setTheme] = useState<"dark" | "light">("dark");
  const [open, setOpen] = useState(false);
  const menuRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const onScroll = () => {
      setScrolled(window.scrollY > 24);

      // Which themed section is under the nav bar right now?
      const probe = 40;
      const sections = document.querySelectorAll<HTMLElement>("[data-nav-theme]");
      let current: "dark" | "light" = "dark";
      sections.forEach((s) => {
        const r = s.getBoundingClientRect();
        if (r.top <= probe && r.bottom >= probe) {
          current = s.dataset.navTheme === "light" ? "light" : "dark";
        }
      });
      setTheme(current);
    };
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => window.removeEventListener("scroll", onScroll);
  }, []);

  // Close the mobile menu on outside click / escape / anchor navigation.
  useEffect(() => {
    if (!open) return;
    const onDown = (e: PointerEvent) => {
      if (!menuRef.current?.contains(e.target as Node)) setOpen(false);
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") setOpen(false);
    };
    window.addEventListener("pointerdown", onDown);
    window.addEventListener("keydown", onKey);
    return () => {
      window.removeEventListener("pointerdown", onDown);
      window.removeEventListener("keydown", onKey);
    };
  }, [open]);

  return (
    <header
      className={`${styles.nav} ${scrolled ? styles.scrolled : ""} ${
        theme === "light" ? styles.onLight : styles.onDark
      }`}
    >
      <div className={styles.inner} ref={menuRef}>
        <a href="#top" className={styles.brand} aria-label="droma — home">
          <DromaWordmark className={styles.brandWord} title={null} />
        </a>

        <nav className={styles.links} aria-label="Primary">
          {LINKS.map((l) => (
            <a key={l.href} href={l.href} className={styles.link}>
              {l.label}
            </a>
          ))}
        </nav>

        <div className={styles.actions}>
          <a
            href="#join"
            className={`btn ${theme === "light" ? "btn-primary" : "btn-primary-light"} ${styles.cta}`}
            onClick={() => track("cta_join_click", { placement: "nav" })}
          >
            Join early access
          </a>
          <button
            className={styles.menuBtn}
            aria-expanded={open}
            aria-controls="mobile-menu"
            aria-label={open ? "Close menu" : "Open menu"}
            onClick={() => setOpen((v) => !v)}
          >
            <span className={`${styles.menuIcon} ${open ? styles.menuIconOpen : ""}`} aria-hidden="true">
              <i />
              <i />
            </span>
          </button>
        </div>

        <div id="mobile-menu" className={`${styles.sheet} ${open ? styles.sheetOpen : ""}`}>
          {LINKS.map((l) => (
            <a key={l.href} href={l.href} className={styles.sheetLink} onClick={() => setOpen(false)}>
              {l.label}
            </a>
          ))}
          <a
            href="#join"
            className={`btn btn-primary ${styles.sheetCta}`}
            onClick={() => {
              setOpen(false);
              track("cta_join_click", { placement: "mobile-menu" });
            }}
          >
            Join early access
          </a>
        </div>
      </div>
    </header>
  );
}
