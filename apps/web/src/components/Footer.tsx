import { DromaWordmark } from "@/components/brand/DromaWordmark";
import styles from "./Footer.module.css";

const COLUMNS = [
  {
    title: "Product",
    links: [
      { label: "Product", href: "#product" },
      { label: "How it works", href: "#how-it-works" },
      { label: "Marketplace", href: "#marketplace" },
    ],
  },
  {
    title: "Explore",
    links: [
      { label: "The map", href: "#map" },
      { label: "Passport", href: "#passport" },
      { label: "Mission", href: "#mission" },
    ],
  },
  {
    title: "Company",
    links: [
      { label: "Privacy", href: "/privacy" },
      { label: "Terms", href: "/terms" },
      { label: "Contact", href: "mailto:hello@droma.app" },
    ],
  },
];

const SOCIALS = ["Instagram", "TikTok", "X"];

export function Footer() {
  return (
    <footer className={`surface-white ${styles.footer}`} data-nav-theme="light">
      <div className={`container ${styles.inner}`}>
        <div className={styles.brandCol}>
          <a href="#top" className={styles.brand} aria-label="droma — back to top">
            <DromaWordmark className={styles.word} title={null} />
          </a>
          <p className={styles.tag}>Where play begins.</p>
          <p className={styles.launch}>
            <span className={styles.launchDot} aria-hidden="true" />
            Launching with tennis
          </p>
        </div>

        <nav className={styles.cols} aria-label="Footer">
          {COLUMNS.map((col) => (
            <div key={col.title} className={styles.col}>
              <p className={styles.colTitle}>{col.title}</p>
              <ul className={styles.colList}>
                {col.links.map((l) => (
                  <li key={l.label}>
                    <a className={styles.link} href={l.href}>
                      {l.label}
                    </a>
                  </li>
                ))}
              </ul>
            </div>
          ))}

          <div className={styles.col}>
            <p className={styles.colTitle}>Social</p>
            <ul className={styles.colList}>
              {SOCIALS.map((s) => (
                <li key={s}>
                  <span className={styles.soon} title="Coming soon">
                    {s}
                    <em>soon</em>
                  </span>
                </li>
              ))}
            </ul>
          </div>
        </nav>
      </div>

      <div className={`container ${styles.legal}`}>
        <p>© 2026 Droma. All rights reserved.</p>
        <p className={styles.legalNote}>
          Droma — from the Greek <i>dromos</i>: a course in motion.
        </p>
      </div>
    </footer>
  );
}
