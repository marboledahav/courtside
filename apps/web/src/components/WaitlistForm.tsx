"use client";

import { useRef, useState, type FormEvent } from "react";
import { track } from "@/lib/analytics";
import { startCelebration } from "@/lib/scrollState";
import styles from "./WaitlistForm.module.css";

const EMAIL_RE = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

const SPORT_OPTIONS = [
  "Tennis",
  "Pickleball",
  "Basketball",
  "Soccer",
  "Running",
  "Golf",
  "Volleyball",
  "Other",
];

export function WaitlistForm() {
  const [status, setStatus] = useState<"idle" | "submitting" | "success" | "error">("idle");
  const [emailError, setEmailError] = useState<string | null>(null);
  const [serverError, setServerError] = useState<string | null>(null);
  const emailRef = useRef<HTMLInputElement>(null);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (status === "submitting") return;

    const form = e.currentTarget;
    const data = new FormData(form);
    const email = String(data.get("email") ?? "").trim();
    const area = String(data.get("area") ?? "").trim();
    const sport = String(data.get("sport") ?? "");

    if (!EMAIL_RE.test(email)) {
      setEmailError("Enter a valid email so we can send your invite.");
      emailRef.current?.focus();
      return;
    }
    setEmailError(null);
    setServerError(null);
    setStatus("submitting");
    track("waitlist_submit", { sport });

    try {
      const res = await fetch("/api/waitlist", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, area, sport }),
      });
      const body = await res.json().catch(() => null);
      if (res.ok && body?.ok) {
        setStatus("success");
        startCelebration();
        track("waitlist_success", { sport });
      } else if (res.status === 400) {
        setStatus("idle");
        setEmailError("That email doesn't look right — mind checking it?");
        emailRef.current?.focus();
        track("waitlist_error", { kind: "validation" });
      } else {
        setStatus("error");
        setServerError("Something went wrong on our side. Please try again in a moment.");
        track("waitlist_error", { kind: "server" });
      }
    } catch {
      setStatus("error");
      setServerError("Couldn't reach the server. Check your connection and try again.");
      track("waitlist_error", { kind: "network" });
    }
  }

  if (status === "success") {
    return (
      <div className={styles.success} role="status">
        <span className={styles.successRing} aria-hidden="true">
          <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round">
            <path d="M4 12.5 9.5 18 20 6.5" />
          </svg>
        </span>
        <p className={styles.successTitle}>You&apos;re on the list.</p>
        <p className={styles.successCopy}>
          We&apos;ll email you when Droma opens in your area — starting with tennis.
        </p>
      </div>
    );
  }

  return (
    <form className={styles.form} onSubmit={onSubmit} noValidate aria-label="Join the Droma early access waitlist">
      <div className={styles.row}>
        <div className={styles.field}>
          <label htmlFor="wl-email" className={styles.label}>
            Email
          </label>
          <input
            ref={emailRef}
            id="wl-email"
            name="email"
            type="email"
            autoComplete="email"
            required
            placeholder="you@example.com"
            className={`${styles.input} ${emailError ? styles.inputError : ""}`}
            aria-invalid={emailError ? true : undefined}
            aria-describedby={emailError ? "wl-email-error" : undefined}
            onInput={() => setEmailError(null)}
          />
          {emailError ? (
            <p id="wl-email-error" className={styles.error}>
              {emailError}
            </p>
          ) : null}
        </div>

        <div className={styles.field}>
          <label htmlFor="wl-area" className={styles.label}>
            City or area <span className={styles.optional}>optional</span>
          </label>
          <input
            id="wl-area"
            name="area"
            type="text"
            autoComplete="address-level2"
            placeholder="e.g. Austin, TX"
            className={styles.input}
            maxLength={120}
          />
        </div>
      </div>

      <div className={styles.rowSubmit}>
        <div className={styles.field}>
          <label htmlFor="wl-sport" className={styles.label}>
            Primary sport
          </label>
          <div className={styles.selectWrap}>
            <select id="wl-sport" name="sport" className={styles.select} defaultValue="Tennis">
              {SPORT_OPTIONS.map((s) => (
                <option key={s}>{s}</option>
              ))}
            </select>
          </div>
        </div>

        <button
          type="submit"
          className={`btn btn-green ${styles.submit}`}
          disabled={status === "submitting"}
        >
          {status === "submitting" ? (
            <>
              <span className={styles.spinner} aria-hidden="true" />
              Joining…
            </>
          ) : (
            "Join Droma"
          )}
        </button>
      </div>

      <p className={styles.privacyNote}>
        One profile for playing, offering sessions, and coaching. No spam —
        your email never becomes a public page.
      </p>

      <div aria-live="polite" className={styles.liveRegion}>
        {serverError ? <p className={styles.error}>{serverError}</p> : null}
      </div>
    </form>
  );
}
