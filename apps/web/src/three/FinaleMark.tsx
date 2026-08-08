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
import { ss, layout, visibleSize, MARK_WORLD, finaleTransform } from "./sceneShared";

const TUBULAR = 220;
const RADIAL = 14;
const STEM_TUBULAR = 110;

/**
 * The finale: the network contracts back into the Droma mark. On
 * waitlist success a green runner completes the route into the
 * endpoint, which flares.
 */
export function FinaleMark() {
  const group = useRef<THREE.Group>(null!);
  const courseMesh = useRef<THREE.Mesh>(null!);
  const stemMesh = useRef<THREE.Mesh>(null!);
  const nodeRing = useRef<THREE.Mesh>(null!);
  const endRing = useRef<THREE.Mesh>(null!);
  const runner = useRef<THREE.Mesh>(null!);
  const burst = useRef<THREE.Mesh>(null!);

  const { courseGeo, stemGeo, nodeSpec, endSpec, courseCurve, mats } = useMemo(() => {
    const courseCurve = buildCourseCurve();
    const courseGeo = new THREE.TubeGeometry(courseCurve, TUBULAR, TUBE_RADIUS, RADIAL, false);
    const stemGeo = new THREE.TubeGeometry(buildStemCurve(), STEM_TUBULAR, TUBE_RADIUS, RADIAL, false);
    const white = new THREE.MeshPhysicalMaterial({
      color: "#ffffff",
      roughness: 0.34,
      metalness: 0.02,
      clearcoat: 0.55,
      clearcoatRoughness: 0.4,
      transparent: true,
      opacity: 0,
    });
    const green = new THREE.MeshPhysicalMaterial({
      color: "#22c55e",
      emissive: "#22c55e",
      emissiveIntensity: 0.4,
      roughness: 0.3,
      transparent: true,
      opacity: 0,
    });
    const runnerMat = new THREE.MeshBasicMaterial({ color: "#7cf3a8", transparent: true, opacity: 0 });
    const burstMat = new THREE.MeshBasicMaterial({
      color: "#22c55e",
      transparent: true,
      opacity: 0,
      side: THREE.DoubleSide,
    });
    return {
      courseGeo,
      stemGeo,
      courseCurve,
      nodeSpec: nodeRingSpec(),
      endSpec: endRingSpec(),
      mats: { white, green, runnerMat, burstMat },
    };
  }, []);

  const tmp = useRef(new THREE.Vector3());

  useFrame(({ clock, camera, size }) => {
    const t = clock.elapsedTime;
    const { finaleT, celebrate, celebrateAt } = sceneState;

    const g = group.current;
    const present = finaleT > 0.02;
    g.visible = present;
    if (!present) return;

    // Portrait: shrink to the visible width and lift the mark above the
    // waitlist form so it reads as a backdrop, not as noise behind the
    // input labels.
    let scale = 1;
    let y = 0.35;
    if (layout.mobile) {
      const view = visibleSize(
        (camera as THREE.PerspectiveCamera).fov,
        camera.position.z + 0.6,
        size.width / size.height
      );
      scale = Math.min(0.72, (view.w * 0.62) / MARK_WORLD.w);
      y = view.h * 0.5 - (MARK_WORLD.h * scale) / 2 - view.h * 0.04;
    }
    g.scale.setScalar(scale);
    g.position.set(0, y, -0.6);
    finaleTransform.scale = scale;
    finaleTransform.y = y;
    g.rotation.y = Math.sin(t * 0.26) * 0.045 + sceneState.pointerX * 0.06;
    g.rotation.x = Math.sin(t * 0.4) * 0.02 + sceneState.pointerY * 0.04;

    const courseIn = ss(finaleT, 0.3, 0.78);
    const stemIn = ss(finaleT, 0.44, 0.86);
    courseMesh.current.geometry.setDrawRange(0, Math.floor(courseIn * TUBULAR) * RADIAL * 6);
    stemMesh.current.geometry.setDrawRange(0, Math.floor(stemIn * STEM_TUBULAR) * RADIAL * 6);

    // On a phone the copy and form sit over the mark rather than beside
    // it, so it steps back to a watermark instead of competing.
    const veil = layout.mobile ? 0.4 : 1;
    const bodyAlpha = ss(finaleT, 0.28, 0.5) * veil;
    mats.white.opacity = bodyAlpha;
    nodeRing.current.scale.setScalar(Math.max(0.001, ss(courseIn, 0.02, 0.2)));

    const endIn = ss(finaleT, 0.8, 0.92);
    const idlePulse = 1 + Math.sin(t * 2.3) * 0.05;

    // Celebration: runner travels the course, endpoint flares.
    let flare = 0;
    if (celebrate) {
      const since = (performance.now() - celebrateAt) / 1000;
      const travel = THREE.MathUtils.clamp(since / 1.6, 0, 1);
      const eased = travel * travel * (3 - 2 * travel);
      if (travel < 1) {
        courseCurve.getPointAt(eased, tmp.current);
        runner.current.position.copy(tmp.current);
        mats.runnerMat.opacity = 0.95;
        runner.current.scale.setScalar(1 + Math.sin(since * 14) * 0.15);
      } else {
        mats.runnerMat.opacity = Math.max(0, 0.95 - (since - 1.6) * 3);
        runner.current.position.copy(endSpec.position);
      }
      flare = THREE.MathUtils.clamp(1 - Math.abs(since - 1.65) / 0.9, 0, 1);
      // expanding burst ring at the endpoint
      const burstPhase = THREE.MathUtils.clamp((since - 1.55) / 1.1, 0, 1);
      burst.current.position.copy(endSpec.position);
      burst.current.scale.setScalar(0.4 + burstPhase * 3.2);
      mats.burstMat.opacity = burstPhase > 0 ? (1 - burstPhase) * 0.55 : 0;
    } else {
      mats.runnerMat.opacity = 0;
      mats.burstMat.opacity = 0;
    }

    endRing.current.scale.setScalar(Math.max(0.001, endIn * idlePulse * (1 + flare * 0.35)));
    mats.green.opacity = Math.max(bodyAlpha, endIn * (layout.mobile ? 0.75 : 1));
    mats.green.emissiveIntensity = 0.4 + Math.sin(t * 2.3) * 0.07 + flare * 1.5;
  });

  return (
    <group ref={group}>
      <mesh ref={courseMesh} geometry={courseGeo} material={mats.white} />
      <mesh ref={stemMesh} geometry={stemGeo} material={mats.white} />
      <mesh ref={nodeRing} position={nodeSpec.position} material={mats.white}>
        <torusGeometry args={[nodeSpec.radius, nodeSpec.tube, 12, 40]} />
      </mesh>
      <mesh ref={endRing} position={endSpec.position} material={mats.green}>
        <torusGeometry args={[endSpec.radius, endSpec.tube, 12, 44]} />
      </mesh>
      <mesh ref={runner} material={mats.runnerMat}>
        <sphereGeometry args={[0.075, 14, 14]} />
      </mesh>
      <mesh ref={burst} material={mats.burstMat}>
        <ringGeometry args={[0.94, 1, 48]} />
      </mesh>
    </group>
  );
}
