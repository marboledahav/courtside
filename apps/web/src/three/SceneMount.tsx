"use client";

import { useEffect, useState } from "react";
import dynamic from "next/dynamic";
import { sceneState } from "@/lib/scrollState";
import { prefersReducedMotion } from "@/lib/useReducedMotion";
import styles from "./scene.module.css";

const Scene = dynamic(() => import("./Scene"), { ssr: false });

function supportsWebGL(): boolean {
  try {
    const c = document.createElement("canvas");
    return !!(
      window.WebGLRenderingContext &&
      (c.getContext("webgl2") || c.getContext("webgl"))
    );
  } catch {
    return false;
  }
}

/**
 * Mounts the shared WebGL canvas behind the page. When WebGL is missing
 * or the visitor prefers reduced motion, sets `data-webgl="no"` on the
 * root element instead — sections then show their static compositions
 * and collapse their scroll runways.
 */
export function SceneMount() {
  const [ready, setReady] = useState(false);

  useEffect(() => {
    const ok = supportsWebGL() && !prefersReducedMotion();
    document.documentElement.dataset.webgl = ok ? "yes" : "no";
    setReady(ok);
    if (!ok) return;

    const onPointer = (e: PointerEvent) => {
      if (e.pointerType !== "mouse") return;
      sceneState.pointerX = (e.clientX / window.innerWidth) * 2 - 1;
      sceneState.pointerY = (e.clientY / window.innerHeight) * 2 - 1;
    };
    window.addEventListener("pointermove", onPointer, { passive: true });
    return () => window.removeEventListener("pointermove", onPointer);
  }, []);

  return (
    <div className={styles.host} aria-hidden="true">
      {ready ? <Scene /> : null}
    </div>
  );
}
