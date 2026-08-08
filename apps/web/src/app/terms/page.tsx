import type { Metadata } from "next";
import Link from "next/link";
import styles from "../legal.module.css";

export const metadata: Metadata = {
  title: "Terms — droma",
  description: "Terms for using the Droma website and early-access waitlist.",
};

export default function TermsPage() {
  return (
    <main className={styles.page}>
      <div className={styles.inner}>
        <Link href="/" className={styles.back}>
          ← droma
        </Link>
        <h1 className={styles.title}>Terms</h1>
        <p className={styles.updated}>Last updated August 2026</p>

        <section className={styles.block}>
          <h2>This site</h2>
          <p>
            This website presents Droma, an upcoming map-first marketplace for
            local sports, and lets you join an early-access waitlist. Content
            on this site — including example players, coaches, sessions, and
            statistics — is illustrative and doesn&apos;t depict real people or
            live activity.
          </p>
        </section>

        <section className={styles.block}>
          <h2>The waitlist</h2>
          <p>
            Joining the waitlist doesn&apos;t create an account and doesn&apos;t
            guarantee access, timing, pricing, or availability of any feature.
            We may invite people in stages by area and sport.
          </p>
        </section>

        <section className={styles.block}>
          <h2>Brand</h2>
          <p>
            The Droma name, course mark, and wordmark belong to Droma. Please
            don&apos;t reuse them without permission.
          </p>
        </section>

        <section className={styles.block}>
          <h2>Questions</h2>
          <p>
            Reach us at <a href="mailto:hello@droma.app">hello@droma.app</a>.
          </p>
        </section>
      </div>
    </main>
  );
}
