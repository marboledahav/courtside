"use client";

import { useMemo, useRef } from "react";
import { useFrame } from "@react-three/fiber";
import * as THREE from "three";
import { sceneState } from "@/lib/scrollState";
import {
  buildCourseCurve,
  buildStemCurve,
  nodeRingSpec,
  endRingSpec,
  TUBE_RADIUS,
} from "./markCurves";
import { ss, heroMarkWorld, layout, visibleSize, MARK_WORLD } from "./sceneShared";

const TUBULAR = 220;
const RADIAL = 14;
const STEM_TUBULAR = 110;

const WHITE = new THREE.Color("#ffffff");
const GREEN = new THREE.Color("#22c55e");

/**
 * The hero Droma mark: ceramic tube splines that draw themselves in,
 * float with the cursor, then unfold onto the field as the network
 * section takes over.
 */
export function HeroNetworkMark() {
  const group = useRef<THREE.Group>(null!);
  const courseMesh = useRef<THREE.Mesh>(null!);
  const stemMesh = useRef<THREE.Mesh>(null!);
  const nodeRing = useRef<THREE.Mesh>(null!);
  const endRing = useRef<THREE.Mesh>(null!);

  const { courseGeo, stemGeo, nodeSpec, endSpec, materials } = useMemo(() => {
    const courseGeo = new THREE.TubeGeometry(buildCourseCurve(), TUBULAR, TUBE_RADIUS, RADIAL, false);
    const stemGeo = new THREE.TubeGeometry(buildStemCurve(), STEM_TUBULAR, TUBE_RADIUS, RADIAL, false);
    const white = new THREE.MeshPhysicalMaterial({
      color: WHITE,
      roughness: 0.34,
      metalness: 0.02,
      clearcoat: 0.55,
      clearcoatRoughness: 0.4,
      transparent: true,
    });
    const greenMat = new THREE.MeshPhysicalMaterial({
      color: GREEN,
      emissive: GREEN,
      emissiveIntensity: 0.38,
      roughness: 0.3,
      metalness: 0.02,
      clearcoat: 0.4,
      transparent: true,
    });
    return {
      courseGeo,
      stemGeo,
      nodeSpec: nodeRingSpec(),
      endSpec: endRingSpec(),
      materials: { white, greenMat },
    };
  }, []);

  const startTime = useRef<number | null>(null);
  const hoverLerp = useRef(0);
  const tmpV = useRef(new THREE.Vector3());

  useFrame(({ clock, camera, size }) => {
    const g = group.current;
    if (!g) return;
    const t = clock.elapsedTime;
    if (startTime.current === null) startTime.current = t;
    const since = t - startTime.current;

    const { heroT, networkT, sportT, finaleT, pointerX, pointerY } = sceneState;

    // -- visibility window: hero through early network -------------------
    const unfold = ss(networkT, 0.06, 0.5);
    const fade = 1 - ss(networkT, 0.24, 0.48);
    const gone = fade <= 0.01 || sportT > 0.5 || finaleT > 0.01;
    g.visible = !gone;
    if (gone) return;

    // -- intro self-draw -------------------------------------------------
    const courseIn = ss(since, 0.15, 1.75);
    const stemIn = ss(since, 0.7, 1.9);
    courseMesh.current.geometry.setDrawRange(0, Math.floor(courseIn * TUBULAR) * RADIAL * 6);
    stemMesh.current.geometry.setDrawRange(0, Math.floor(stemIn * STEM_TUBULAR) * RADIAL * 6);
    nodeRing.current.scale.setScalar(Math.max(0.001, ss(since, 0.05, 0.45)));

    // -- placement: responsive float, opening with heroT, unfolding ------
    // On portrait the frustum is far narrower than it is tall, so the
    // mark is sized from the actual visible width and parked in the top
    // third — the headline owns the bottom half and is never behind it.
    let targetX = 1.62;
    let targetY = 0.05;
    let baseScale = 1;
    if (layout.mobile) {
      const view = visibleSize(
        (camera as THREE.PerspectiveCamera).fov,
        camera.position.z,
        size.width / size.height
      );
      targetX = 0;
      baseScale = Math.min(0.62, (view.w * 0.66) / MARK_WORLD.w);
      // Sit the mark's centre in the upper third of the frame.
      targetY = view.h * 0.5 - (MARK_WORLD.h * baseScale) / 2 - view.h * 0.035;
    }
    const targetScale = baseScale * (1 + heroT * 0.35 + unfold * 0.5);

    const floatY = Math.sin(t * 0.6) * 0.055 * (1 - unfold);
    g.position.set(
      THREE.MathUtils.lerp(targetX, 0, unfold),
      THREE.MathUtils.lerp(targetY, layout.mobile ? -0.4 : -1.1, unfold) + floatY,
      THREE.MathUtils.lerp(0, -1.4, unfold)
    );
    g.scale.setScalar(targetScale);

    g.rotation.y = Math.sin(t * 0.32) * 0.055 * (1 - unfold) + pointerX * 0.13 * (1 - unfold);
    g.rotation.x =
      -unfold * 1.42 - heroT * 0.2 + pointerY * 0.085 * (1 - unfold) + Math.sin(t * 0.45) * 0.02 * (1 - unfold);

    heroMarkWorld.copy(g.position);

    // -- endpoint hover response ----------------------------------------
    const endWorld = tmpV.current.copy(endSpec.position).applyMatrix4(g.matrixWorld);
    endWorld.project(camera);
    const d = Math.hypot(endWorld.x - pointerX, endWorld.y - pointerY);
    const hoverTarget = d < 0.12 ? 1 : 0;
    hoverLerp.current += (hoverTarget - hoverLerp.current) * 0.08;
    sceneState.endpointHover = hoverLerp.current > 0.5;

    const endVisible = stemIn > 0.96 || courseIn > 0.96;
    const pulse = 1 + Math.sin(t * 2.2) * 0.045;
    endRing.current.scale.setScalar(
      Math.max(0.001, (endVisible ? 1 : 0) * pulse * (1 + hoverLerp.current * 0.22))
    );
    materials.greenMat.emissiveIntensity = 0.38 + hoverLerp.current * 0.75 + Math.sin(t * 2.2) * 0.06;

    // -- fades -----------------------------------------------------------
    materials.white.opacity = fade;
    materials.greenMat.opacity = fade;
  });

  return (
    <group ref={group}>
      <mesh ref={courseMesh} geometry={courseGeo} material={materials.white} />
      <mesh ref={stemMesh} geometry={stemGeo} material={materials.white} />
      <mesh ref={nodeRing} position={nodeSpec.position} material={materials.white}>
        <torusGeometry args={[nodeSpec.radius, nodeSpec.tube, 12, 40]} />
      </mesh>
      <mesh ref={endRing} position={endSpec.position} material={materials.greenMat}>
        <torusGeometry args={[endSpec.radius, endSpec.tube, 12, 44]} />
      </mesh>
    </group>
  );
}
