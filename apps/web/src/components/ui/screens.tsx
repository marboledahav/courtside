import styles from "./productUI.module.css";

/* Illustrative Droma app screens for the marketing narrative.
   All content is decorative (wrapped by PhoneFrame's aria treatment). */

/**
 * The map-first home screen: the map pans, a nearby player's avatar is
 * tapped, and their mini profile sheet slides up — one loop, pure CSS.
 */
export function MapScreen() {
  return (
    <div className={`${styles.screen} ${styles.screenMap}`}>
      <div className={styles.mapSearch}>
        <span className={styles.mapSearchPin} />
        Riverside area
        <span className={styles.mapSearchMeta}>2 mi</span>
      </div>
      <div className={styles.mapChips}>
        <span className={`${styles.chip} ${styles.chipActive} ${styles.chipSm}`}>Tennis</span>
        <span className={`${styles.chip} ${styles.chipSm}`}>Today</span>
        <span className={`${styles.chip} ${styles.chipSm}`}>Free</span>
      </div>

      <div className={styles.mapViewport}>
        <div className={styles.mapPan}>
          <svg className={styles.mapStreets} viewBox="0 0 400 460" aria-hidden="true">
            <g stroke="#dfe4ec" strokeWidth="2" fill="none">
              <path d="M -20 120 H 420" />
              <path d="M -20 330 H 250 Q 274 330 274 306 V -20" />
              <path d="M 96 480 V 210 Q 96 186 120 186 H 420" />
              <path d="M -20 250 H 40 Q 64 250 64 274 V 480" />
              <path d="M 190 -20 V 60 Q 190 84 214 84 H 420" />
            </g>
            <g stroke="#d4dae4" strokeWidth="2.4" fill="none">
              <rect x="150" y="240" width="88" height="120" rx="10" />
              <path d="M 150 300 H 238" />
              <path d="M 172 240 V 360 M 216 240 V 360" opacity="0.6" />
            </g>
          </svg>

          {/* pins */}
          <span className={`${styles.mapYou}`} style={{ left: "46%", top: "64%" }}>
            <i className={styles.mapYouPulse} />
            You
          </span>

          <span className={`${styles.mapPin} ${styles.mapPinTarget}`} style={{ left: "62%", top: "30%" }}>
            <i className={styles.tapRipple} />
            JM
            <em className={styles.pinTag}>4.0</em>
          </span>
          <span className={styles.mapPin} style={{ left: "22%", top: "40%" }}>
            PS
            <em className={styles.pinTag}>3.5</em>
          </span>
          <span className={`${styles.mapPin} ${styles.mapPinCoach}`} style={{ left: "30%", top: "76%" }}>
            DK
            <em className={styles.pinTag}>Coach</em>
          </span>
          {/* Kept clear of the right edge — its tag is the widest one
              and the viewport clips at narrow phone widths. */}
          <span className={`${styles.mapDot}`} style={{ left: "68%", top: "58%" }}>
            <em className={styles.pinTagWide}>Open rally · 6:30</em>
          </span>
          <span className={`${styles.mapCourt}`} style={{ left: "49%", top: "47%" }}>
            <em className={styles.pinTagWide}>Riverside · 4 courts</em>
          </span>
        </div>

        {/* mini profile sheet */}
        <div className={styles.mapSheet}>
          <span className={styles.sheetHandle} />
          <div className={styles.sheetRow}>
            <span className={styles.avatar}>JM</span>
            <div className={styles.matchBody}>
              <p className={styles.rowTitle}>Jordan M.</p>
              <p className={styles.rowMeta}>4.0 · 0.9 mi · free tonight</p>
            </div>
            <span className={styles.fitBadge}>Strong fit</span>
          </div>
          <div className={styles.sheetChips}>
            <span className={`${styles.chip} ${styles.chipSm}`}>Singles</span>
            <span className={`${styles.chip} ${styles.chipSm}`}>Evenings</span>
            <span className={`${styles.chip} ${styles.chipSm}`}>Riverside</span>
          </div>
          <div className={`${styles.primaryAction} ${styles.sheetAction}`}>Request to play</div>
        </div>
      </div>
    </div>
  );
}

export function ComposerScreen() {
  return (
    <div className={styles.screen}>
      <div className={styles.screenHeader}>
        <span className={styles.screenTitle}>Post availability</span>
        <span className={styles.closePill}>✕</span>
      </div>

      <p className={styles.fieldLabel}>Activity</p>
      <div className={styles.chipRow}>
        <span className={`${styles.chip} ${styles.chipActive}`}>Tennis · Singles</span>
        <span className={styles.chip}>Doubles</span>
        <span className={styles.chip}>Lesson</span>
      </div>

      <p className={styles.fieldLabel}>When</p>
      <div className={styles.chipRow}>
        <span className={`${styles.chip} ${styles.chipActive}`}>Tonight 6–8</span>
        <span className={styles.chip}>Tomorrow AM</span>
        <span className={styles.chip}>Weekend</span>
      </div>

      <p className={styles.fieldLabel}>Level</p>
      <div className={styles.levelTrack}>
        <span className={styles.levelFill} />
        <span className={styles.levelHandle} style={{ left: "38%" }} />
        <span className={styles.levelHandle} style={{ left: "72%" }} />
      </div>
      <div className={styles.levelScale}>
        <span>3.0</span>
        <span className={styles.levelValue}>3.5 – 4.5</span>
        <span>5.0</span>
      </div>

      <div className={styles.rowItem}>
        <span className={styles.pinDot} />
        <div>
          <p className={styles.rowTitle}>Riverside Courts area</p>
          <p className={styles.rowMeta}>General playing area · exact spot stays private</p>
        </div>
        <span className={styles.chevron}>›</span>
      </div>

      <div className={styles.primaryAction}>Post availability</div>
      <p className={styles.footNote}>Visible to compatible players nearby</p>
    </div>
  );
}

export function MatchScreen() {
  return (
    <div className={styles.screen}>
      <div className={styles.screenHeader}>
        <span className={styles.screenTitle}>Your fits</span>
        <span className={styles.filterPill}>Tonight</span>
      </div>

      <div className={`${styles.matchCard} ${styles.matchCardBest}`}>
        <span className={styles.avatar}>JM</span>
        <div className={styles.matchBody}>
          <p className={styles.rowTitle}>Jordan M.</p>
          <p className={styles.rowMeta}>4.0 · 0.9 mi · plays evenings</p>
        </div>
        <span className={styles.fitBadge}>Strong fit</span>
      </div>
      <div className={styles.matchDetail}>
        <span className={styles.matchDetailDot} />
        Both free 6:30 – 8:00 · Riverside Courts
      </div>

      <div className={styles.matchCard}>
        <span className={`${styles.avatar} ${styles.avatarGray}`}>PS</span>
        <div className={styles.matchBody}>
          <p className={styles.rowTitle}>Priya S.</p>
          <p className={styles.rowMeta}>3.5 · 1.4 mi · weekend mornings</p>
        </div>
        <span className={`${styles.fitBadge} ${styles.fitBadgeSoft}`}>Good fit</span>
      </div>

      <div className={styles.matchCard}>
        <span className={`${styles.avatar} ${styles.avatarGray}`}>DK</span>
        <div className={styles.matchBody}>
          <p className={styles.rowTitle}>Dan K. · Coach</p>
          <p className={styles.rowMeta}>Practice partner · $30 / hr</p>
        </div>
        <span className={`${styles.fitBadge} ${styles.fitBadgeSoft}`}>Available</span>
      </div>

      <p className={styles.footNote}>Matched by availability, distance, level, and intent</p>
    </div>
  );
}

export function ConfirmScreen() {
  return (
    <div className={styles.screen}>
      <div className={styles.screenHeader}>
        <span className={styles.screenTitle}>Session</span>
      </div>

      <div className={styles.sessionCard}>
        <div className={styles.sessionConfirmed}>
          <span className={styles.checkRing}>
            <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round">
              <path d="M4 12.5 9.5 18 20 6.5" />
            </svg>
          </span>
          Confirmed
        </div>
        <p className={styles.sessionTitle}>Tennis with Jordan M.</p>
        <p className={styles.sessionWhen}>Tuesday · 6:30 PM</p>

        <div className={styles.rowItem}>
          <span className={styles.pinDot} />
          <div>
            <p className={styles.rowTitle}>Riverside Park · Court 3</p>
            <p className={styles.rowMeta}>Lights · free after 6 PM · 0.8 mi</p>
          </div>
        </div>

        <div className={styles.rowItem}>
          <span className={styles.avatarStack}>
            <span className={styles.avatarSm}>You</span>
            <span className={`${styles.avatarSm} ${styles.avatarSmB}`}>JM</span>
          </span>
          <div>
            <p className={styles.rowTitle}>You and Jordan</p>
            <p className={styles.rowMeta}>Singles · first session together</p>
          </div>
        </div>
      </div>

      <div className={styles.calRow}>
        <span className={styles.calIcon}>
          <svg viewBox="0 0 20 20" width="14" height="14" fill="none" stroke="currentColor" strokeWidth="1.6">
            <rect x="2.5" y="4" width="15" height="13.5" rx="3" />
            <path d="M2.5 8.5h15M6.5 2.5v3M13.5 2.5v3" />
          </svg>
        </span>
        Added to your schedule
      </div>
      <p className={styles.footNote}>Show up, play, and connect again anytime</p>
    </div>
  );
}
