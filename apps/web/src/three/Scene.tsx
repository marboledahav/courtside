"use client";

import { useState } from "react";
import { Canvas } from "@react-three/fiber";
import { PerformanceMonitor } from "@react-three/drei";
import * as THREE from "three";
import { Experience } from "./Experience";

export default function Scene() {
  const [dpr, setDpr] = useState<number>(1.75);

  return (
    <Canvas
      frameloop="demand"
      dpr={[1, dpr]}
      camera={{ fov: 34, near: 0.5, far: 40, position: [0, 0.1, 9.4] }}
      gl={{
        antialias: true,
        alpha: true,
        powerPreference: "high-performance",
        toneMapping: THREE.ACESFilmicToneMapping,
      }}
      onCreated={({ gl }) => {
        gl.setClearColor(0x000000, 0);
      }}
    >
      <PerformanceMonitor
        onDecline={() => setDpr(1)}
        onIncline={() => setDpr(Math.min(1.75, window.devicePixelRatio))}
      >
        <Experience />
      </PerformanceMonitor>
    </Canvas>
  );
}
