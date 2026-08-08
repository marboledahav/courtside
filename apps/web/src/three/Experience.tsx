"use client";

import { useEffect, useMemo, useRef } from "react";
import { useFrame, useThree } from "@react-three/fiber";
import * as THREE from "three";
import { RoomEnvironment } from "three/examples/jsm/environments/RoomEnvironment.js";
import { sceneState } from "@/lib/scrollState";
import { ss, layout } from "./sceneShared";
import { HeroNetworkMark } from "./HeroNetworkMark";
import { NodeField } from "./NodeField";
import { SportLinesMesh } from "./SportLinesMesh";
import { FinaleMark } from "./FinaleMark";

const POSES = {
  hero: { pos: new THREE.Vector3(0, 0.1, 9.4), look: new THREE.Vector3(0.35, 0.1, 0) },
  network: { pos: new THREE.Vector3(0, 4.6, 8.6), look: new THREE.Vector3(0, -1.2, -0.3) },
  sport: { pos: new THREE.Vector3(0, 6.6, 5.4), look: new THREE.Vector3(0, -1.3, -0.1) },
  finale: { pos: new THREE.Vector3(0, 0.5, 9.6), look: new THREE.Vector3(0, 0.3, 0) },
};

/**
 * Portrait viewports see a far narrower slice of the world, so the
 * field phases need the camera pulled back and raised to keep the
 * geometry readable. Desktop keeps POSES exactly as authored.
 */
const MOBILE_POSES = {
  hero: { pos: new THREE.Vector3(0, 0.1, 9.4), look: new THREE.Vector3(0, 0.1, 0) },
  network: { pos: new THREE.Vector3(0, 7.4, 13.6), look: new THREE.Vector3(0, -1.2, -0.3) },
  sport: { pos: new THREE.Vector3(0, 11.2, 8.6), look: new THREE.Vector3(0, -1.3, -0.1) },
  finale: { pos: new THREE.Vector3(0, 0.5, 11.4), look: new THREE.Vector3(0, 0.55, 0) },
};

export function Experience() {
  const { gl, scene, camera, invalidate, size } = useThree();

  // Procedural studio environment — no network assets.
  useEffect(() => {
    const pmrem = new THREE.PMREMGenerator(gl);
    const envTex = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
    scene.environment = envTex;
    scene.environmentIntensity = 0.5;
    scene.fog = new THREE.Fog("#081c14", 8.5, 18.5);
    pmrem.dispose();
    return () => {
      envTex.dispose();
      scene.environment = null;
    };
  }, [gl, scene]);

  // Render only while a canvas-backed section is on screen.
  useEffect(() => {
    let raf = 0;
    let timeout: ReturnType<typeof setTimeout> | undefined;
    let disposed = false;
    const sections = Array.from(document.querySelectorAll<HTMLElement>('[data-canvas="on"]'));

    const tick = () => {
      if (disposed) return;
      const vh = window.innerHeight;
      const visible = sections.some((s) => {
        const r = s.getBoundingClientRect();
        return r.bottom > -80 && r.top < vh + 80;
      });
      sceneState.canvasOn = visible;
      if (visible) {
        invalidate();
        raf = requestAnimationFrame(tick);
      } else {
        timeout = setTimeout(() => {
          raf = requestAnimationFrame(tick);
        }, 240);
      }
    };
    raf = requestAnimationFrame(tick);
    return () => {
      disposed = true;
      cancelAnimationFrame(raf);
      if (timeout) clearTimeout(timeout);
    };
  }, [invalidate]);

  const cur = useRef({
    pos: POSES.hero.pos.clone(),
    look: POSES.hero.look.clone(),
  });
  const tmpPos = useMemo(() => new THREE.Vector3(), []);
  const tmpLook = useMemo(() => new THREE.Vector3(), []);

  useFrame((_, delta) => {
    layout.mobile = size.width < 880;

    const { heroT, networkT, sportT, finaleT, pointerX, pointerY } = sceneState;

    const toNetwork = ss(networkT, 0.02, 0.5);
    const toSport = ss(sportT, 0.0, 0.22);
    const toFinale = ss(finaleT, 0.02, 0.4);

    const poses = layout.mobile ? MOBILE_POSES : POSES;

    tmpPos.copy(poses.hero.pos);
    tmpPos.z += heroT * -0.5;
    tmpLook.copy(poses.hero.look);

    tmpPos.lerp(poses.network.pos, toNetwork);
    tmpLook.lerp(poses.network.look, toNetwork);
    tmpPos.lerp(poses.sport.pos, toSport);
    tmpLook.lerp(poses.sport.look, toSport);
    tmpPos.lerp(poses.finale.pos, toFinale);
    tmpLook.lerp(poses.finale.look, toFinale);

    // Cursor parallax — subtle, never on the story's critical axis, and
    // pointless on touch where there is no hover.
    if (!layout.mobile) {
      tmpPos.x += pointerX * 0.22;
      tmpPos.y += -pointerY * 0.14;
    }

    const k = 1 - Math.exp(-delta * 5.2);
    cur.current.pos.lerp(tmpPos, k);
    cur.current.look.lerp(tmpLook, k);
    camera.position.copy(cur.current.pos);
    camera.lookAt(cur.current.look);
  });

  return (
    <>
      <ambientLight intensity={0.32} color="#dfeee6" />
      <directionalLight position={[4, 6, 7]} intensity={1.5} color="#ffffff" />
      <directionalLight position={[-5, 2.5, -4]} intensity={0.7} color="#bfe8d2" />
      <HeroNetworkMark />
      <NodeField />
      <SportLinesMesh />
      <FinaleMark />
    </>
  );
}
