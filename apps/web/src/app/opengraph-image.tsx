import { ImageResponse } from "next/og";
import { DromaMark } from "@/components/brand/DromaMark";
import { DromaWordmark } from "@/components/brand/DromaWordmark";

export const size = { width: 1200, height: 630 };
export const contentType = "image/png";
export const alt = "droma — Find your next session. Launching with tennis.";

/**
 * Brand-only OG card (no rasterized text — the mark and wordmark are
 * real vector paths, so no font files are required at build time).
 */
export default function OgImage() {
  return new ImageResponse(
    (
      <div
        style={{
          width: "100%",
          height: "100%",
          display: "flex",
          flexDirection: "column",
          alignItems: "center",
          justifyContent: "center",
          backgroundImage:
            "radial-gradient(95% 120% at 72% 8%, #143A2A 0%, #0E2A1F 45%, #081C14 100%)",
        }}
      >
        <div style={{ width: 220, height: 220, display: "flex", color: "#FFFFFF" }}>
          <DromaMark />
        </div>
        <div
          style={{
            width: 560,
            height: 150,
            display: "flex",
            color: "#FFFFFF",
            marginTop: 20,
          }}
        >
          <DromaWordmark title={null} />
        </div>
        <div
          style={{
            display: "flex",
            alignItems: "center",
            marginTop: 34,
            gap: 12,
          }}
        >
          <div
            style={{
              width: 10,
              height: 10,
              borderRadius: 10,
              background: "#22C55E",
              display: "flex",
            }}
          />
          <div
            style={{
              width: 210,
              height: 2,
              background: "rgba(255,255,255,0.28)",
              display: "flex",
            }}
          />
          <div
            style={{
              width: 10,
              height: 10,
              borderRadius: 10,
              border: "3px solid #22C55E",
              display: "flex",
            }}
          />
        </div>
      </div>
    ),
    size
  );
}
