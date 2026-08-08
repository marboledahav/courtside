import type { ReactNode } from "react";
import styles from "./productUI.module.css";

/**
 * Minimal iPhone-style shell for product screens. Content is
 * illustrative marketing UI, so internals are hidden from the
 * accessibility tree and described via the figure label.
 */
export function PhoneFrame({ label, children }: { label: string; children: ReactNode }) {
  return (
    <figure className={styles.phone} role="img" aria-label={label}>
      <div className={styles.phoneScreen} aria-hidden="true">
        <div className={styles.statusBar}>
          <span className={styles.statusTime}>9:41</span>
          <span className={styles.statusIcons}>
            <svg width="17" height="11" viewBox="0 0 17 11" fill="currentColor">
              <rect x="0" y="7" width="3" height="4" rx="0.8" />
              <rect x="4.5" y="5" width="3" height="6" rx="0.8" />
              <rect x="9" y="2.5" width="3" height="8.5" rx="0.8" />
              <rect x="13.5" y="0" width="3" height="11" rx="0.8" />
            </svg>
            <svg width="16" height="11" viewBox="0 0 16 11" fill="currentColor">
              <path d="M8 9.2a1.4 1.4 0 1 0 0 2.8 1.4 1.4 0 0 0 0-2.8zM8 5.6c-1.7 0-3.2.7-4.3 1.8l1.3 1.3A4.4 4.4 0 0 1 8 7.4c1.2 0 2.2.5 3 1.3l1.3-1.3A6 6 0 0 0 8 5.6zM8 2C5.3 2 2.9 3 1.1 4.9l1.3 1.3A7.6 7.6 0 0 1 8 3.9c2.2 0 4.1.9 5.6 2.3l1.3-1.3A9.6 9.6 0 0 0 8 2z" transform="translate(0 -2)" />
            </svg>
            <svg width="25" height="12" viewBox="0 0 25 12" fill="none">
              <rect x="0.5" y="0.5" width="21" height="11" rx="3.5" stroke="currentColor" opacity="0.4" />
              <rect x="2" y="2" width="15" height="8" rx="2" fill="currentColor" />
              <path d="M23.5 4v4a2.2 2.2 0 0 0 0-4z" fill="currentColor" opacity="0.4" />
            </svg>
          </span>
        </div>
        {children}
      </div>
    </figure>
  );
}
