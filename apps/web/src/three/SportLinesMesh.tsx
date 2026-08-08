"use client";

import { useMemo, useRef } from "react";
import { useFrame } from "@react-three/fiber";
import * as THREE from "three";
import { sceneState } from "@/lib/scrollState";
import { SPORT_LINES, LINE_COUNT, LINE_POINTS } from "@/lib/sportGeometry";
import { SPORTS } from "@/lib/sports";
import { ss, easeInOut, layout } from "./sceneShared";

const FIELD_Y = -1.32;
const SCALE = 1.18;
/// Portrait sees a much narrower slice of the plane, so the court
/// geometry shrinks to stay a readable shape instead of a set of lines
/// running off both edges.
const MOBILE_SCALE = 0.66;

/**
 * The multi-sport morph: LINE_COUNT hairline loops on the field plane
 * whose vertices interpolate between sport geometries as the section
 * scrolls.
 */
export function SportLinesMesh() {
  const group = useRef<THREE.Group>(null!);

  const { lines, geometries, matMain, matBold } = useMemo(() => {
    const geometries = Array.from({ length: LINE_COUNT }, () => {
      const geo = new THREE.BufferGeometry();
      geo.setAttribute("position", new THREE.BufferAttribute(new Float32Array(LINE_POINTS * 3), 3));
      return geo;
    });
    const matMain = new THREE.LineBasicMaterial({
      color: "#e8f5ee",
      transparent: true,
      opacity: 0,
    });
    const matBold = new THREE.LineBasicMaterial({
      color: "#ffffff",
      transparent: true,
      opacity: 0,
    });
    const lines = geometries.map((geo, idx) => {
      const line = new THREE.Line(geo, idx === 0 ? matBold : matMain);
      line.frustumCulled = false;
      return line;
    });
    return { lines, geometries, matMain, matBold };
  }, []);

  const lastWrite = useRef(-1);

  useFrame(({ clock }) => {
    const { sportT, finaleT } = sceneState;
    const alpha = ss(sportT, 0.015, 0.1) * (1 - ss(finaleT, 0.0, 0.05));

    const g = group.current;
    g.visible = alpha > 0.004;
    if (!g.visible) return;

    matMain.opacity = 0.5 * alpha;
    matBold.opacity = 0.85 * alpha;

    g.rotation.y = Math.sin(clock.elapsedTime * 0.1) * 0.06;

    // Which pair of sports are we between?
    const n = SPORTS.length;
    const local = Math.min(n - 0.0001, Math.max(0, sportT * n));
    const i = Math.floor(local);
    const frac = local - i;
    const hold = 0.6;
    const morph = i >= n - 1 ? 0 : frac <= hold ? 0 : easeInOut((frac - hold) / (1 - hold));

    // Skip vertex writes when nothing changed meaningfully (the scale
    // is part of the key so a resize still re-writes the vertices).
    const scale = layout.mobile ? MOBILE_SCALE : SCALE;
    const writeKey = i + morph + scale * 100;
    if (Math.abs(writeKey - lastWrite.current) < 0.0005) return;
    lastWrite.current = writeKey;

    const a = SPORT_LINES[i];
    const b = SPORT_LINES[Math.min(i + 1, n - 1)];
    for (let l = 0; l < LINE_COUNT; l++) {
      const attr = geometries[l].getAttribute("position") as THREE.BufferAttribute;
      const arr = attr.array as Float32Array;
      for (let p = 0; p < LINE_POINTS; p++) {
        const pa = a[l][p];
        const pb = b[l][p];
        arr[p * 3] = (pa.x + (pb.x - pa.x) * morph) * scale;
        arr[p * 3 + 1] = 0.015;
        arr[p * 3 + 2] = (pa.y + (pb.y - pa.y) * morph) * scale;
      }
      attr.needsUpdate = true;
      geometries[l].computeBoundingSphere();
    }
  });

  return (
    <group ref={group} position={[0, FIELD_Y, 0.15]}>
      {lines.map((line, idx) => (
        <primitive key={idx} object={line} />
      ))}
    </group>
  );
}
