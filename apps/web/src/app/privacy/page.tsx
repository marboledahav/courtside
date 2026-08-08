import type { Metadata } from "next";
import Link from "next/link";
import styles from "../legal.module.css";

export const metadata: Metadata = {
  title: "Privacy — droma",
  description: "How Droma handles your information before and after launch.",
};

export default function PrivacyPage() {
  return (
    <main className={styles.page}>
      <div className={styles.inner}>
        <Link href="/" className={styles.back}>
          ← droma
        </Link>
        <h1 className={styles.title}>Privacy</h1>
        <p className={styles.updated}>Last updated August 2026</p>

        <section className={styles.block}>
          <h2>What we collect right now</h2>
          <p>
            Droma is pre-launch. If you join the waitlist we store the email
            address you give us, and — only if you choose to share them — your
            city or area, whether you play or coach, and your primary sport. We
            use this to invite you when Droma opens near you and to decide
            where to launch next. Nothing else is collected on this site.
          </p>
        </section>

        <section className={styles.block}>
          <h2>What we don&apos;t do</h2>
          <p>
            We don&apos;t sell your information, share it with advertisers, or
            add you to third-party lists. Waitlist data is stored with
            row-level security and is not readable from the browser.
          </p>
        </section>

        <section className={styles.block}>
          <h2>Location, when the app launches</h2>
          <p>
            Droma is built map-first, so location privacy is a design
            constraint, not an afterthought: exact coordinates stay private,
            and anything shown publicly is snapped to a general area of
            roughly half a kilometer.
          </p>
        </section>

        <section className={styles.block}>
          <h2>Removal</h2>
          <p>
            Want off the waitlist? Email{" "}
            <a href="mailto:hello@droma.app">hello@droma.app</a> and we&apos;ll
            delete your entry.
          </p>
        </section>
      </div>
    </main>
  );
}
