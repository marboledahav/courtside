import { ImageResponse } from "next/og";
import { DromaTile } from "@/components/brand/DromaMark";

export const size = { width: 512, height: 512 };
export const contentType = "image/png";

export default function Icon() {
  return new ImageResponse(
    (
      <div style={{ width: "100%", height: "100%", display: "flex" }}>
        <DromaTile />
      </div>
    ),
    size
  );
}
