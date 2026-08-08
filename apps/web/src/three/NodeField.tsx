"use client";

import { useMemo, useRef } from "react";
import { useFrame, useThree } from "@react-three/fiber";
import { Html } from "@react-three/drei";
import * as THREE from "three";
import { sceneState } from "@/lib/scrollState";
import { markScatterPoints } from "./markCurves";
import { ss, makeRng, heroMarkWorld, layout, finaleTransform } from "./sceneShared";
import styles from "./scene.module.css";

const FIELD_Y = -1.32;
const WHITE_COUNT = 30;
const GREEN_COUNT = 6;
const TOTAL = WHITE_COUNT + GREEN_COUNT;

interface NodeData {
  shell: THREE.Vector3; // hero orbit offset around the mark
  field: THREE.Vector3; // position on the map field
  mark: THREE.Vector3; // finale convergence target
  stagger: number;
  speed: number;
}

/** `short` is used on portrait, where the full strings would run off
 *  both edges of the frame. */
const LABELS = [
  { text: "Player · 4.0 · Available tonight", short: "Player · 4.0 · Tonight", node: 2, green: false },
  { text: "Coach · Private session · Tomorrow", short: "Coach · Tomorrow", node: 9, green: false },
  { text: "Court · Lights · 0.8 mi", short: "Court · 0.8 mi", node: 16, green: false },
  { text: "Open session · Free · 6:30 PM", short: "Open session · 6:30", node: WHITE_COUNT + 1, green: true },
];

/** Hand-placed field positions for labeled nodes, composed against the
 *  bottom-left copy block (labels live in the upper two-thirds). */
const PLACED: Record<number, [number, number]> = {
  2: [-2.7, 1.3], // player — left of center
  9: [3.1, -1.7], // coach — upper right
  16: [-4.1, -0.9], // court — upper left
  [WHITE_COUNT + 1]: [1.5, 0.5], // open session — center right
};

/** Route on the field: player → open session (green). */
const ROUTE_FROM = 2;
const ROUTE_TO = WHITE_COUNT + 1;

export function NodeField() {
  /// Reactive (re-renders only on resize) — label anchors are DOM, so
  /// they must be repositioned for portrait rather than left to spill
  /// off the sides of a narrow frame.
  const isNarrow = useThree((s) => s.size.width < 880);
  const whiteRef = useRef<THREE.InstancedMesh>(null!);
  const greenRef = useRef<THREE.InstancedMesh>(null!);
  const streetsRef = useRef<THREE.LineSegments>(null!);
  const discRef = useRef<THREE.Mesh>(null!);
  const routeRef = useRef<THREE.Mesh>(null!);
  const pulseRef = useRef<THREE.Mesh>(null!);
  const labelRefs = useRef<(HTMLDivElement | null)[]>([]);
  const groupRef = useRef<THREE.Group>(null!);

  const { nodes, streetsGeo, mats } = useMemo(() => {
    const rng = makeRng(20260807);
    const markPts = markScatterPoints(TOTAL);

    // Poisson-ish scatter on the field
    const placed: THREE.Vector3[] = [];
    const tryPlace = () => {
      for (let attempts = 0; attempts < 40; attempts++) {
        const p = new THREE.Vector3(
          (rng() - 0.5) * 10.6,
          FIELD_Y,
          (rng() - 0.5) * 7.0 + 0.3
        );
        if (placed.every((q) => q.distanceTo(p) > 1.05)) return p;
      }
      return new THREE.Vector3((rng() - 0.5) * 10.6, FIELD_Y, (rng() - 0.5) * 7.0);
    };

    const nodes: NodeData[] = [];
    for (let i = 0; i < TOTAL; i++) {
      const fixed = PLACED[i];
      const field = fixed ? new THREE.Vector3(fixed[0], FIELD_Y, fixed[1]) : tryPlace();
      placed.push(field);
      const theta = rng() * Math.PI * 2;
      const phi = Math.acos(2 * rng() - 1);
      const r = 2.1 + rng() * 2.3;
      nodes.push({
        shell: new THREE.Vector3(
          r * Math.sin(phi) * Math.cos(theta),
          (r * Math.sin(phi) * Math.sin(theta)) * 0.72,
          r * Math.cos(phi) * 0.6 - 0.4
        ),
        field,
        mark: markPts[i],
        stagger: rng() * 0.3,
        speed: 0.25 + rng() * 0.5,
      });
    }

    // Abstract street linework on the field plane
    const segs: number[] = [];
    const addPolyline = (pts: [number, number][]) => {
      for (let i = 1; i < pts.length; i++) {
        segs.push(pts[i - 1][0], FIELD_Y - 0.02, pts[i - 1][1], pts[i][0], FIELD_Y - 0.02, pts[i][1]);
      }
    };
    addPolyline([[-6.5, -2.2], [6.5, -2.2]]);
    addPolyline([[-6.5, 1.6], [2.2, 1.6], [2.9, 2.3], [2.9, 4.2]]);
    addPolyline([[-3.4, -4.2], [-3.4, 0.4], [-2.7, 1.1], [6.5, 1.1]]);
    addPolyline([[-6.5, -0.6], [-4.6, -0.6], [-3.9, 0.1], [-3.9, 4.2]]);
    addPolyline([[1.4, -4.2], [1.4, -1.2], [2.1, -0.5], [6.5, -0.5]]);
    addPolyline([[4.7, -4.2], [4.7, 4.2]]);
    // court block
    addPolyline([[-1.6, -1.7], [0.6, -1.7], [0.6, -0.1], [-1.6, -0.1], [-1.6, -1.7]]);
    addPolyline([[-0.5, -1.7], [-0.5, -0.1]]);
    const streetsGeo = new THREE.BufferGeometry();
    streetsGeo.setAttribute("position", new THREE.Float32BufferAttribute(segs, 3));

    const mats = {
      white: new THREE.MeshStandardMaterial({
        color: "#ffffff",
        emissive: "#ffffff",
        emissiveIntensity: 0.12,
        roughness: 0.5,
        transparent: true,
        opacity: 0,
      }),
      green: new THREE.MeshStandardMaterial({
        color: "#22c55e",
        emissive: "#22c55e",
        emissiveIntensity: 0.55,
        roughness: 0.45,
        transparent: true,
        opacity: 0,
      }),
      streets: new THREE.LineBasicMaterial({
        color: "#9fd4b8",
        transparent: true,
        opacity: 0,
      }),
      disc: new THREE.MeshBasicMaterial({ color: "#113026", transparent: true, opacity: 0 }),
      route: new THREE.MeshStandardMaterial({
        color: "#22c55e",
        emissive: "#22c55e",
        emissiveIntensity: 0.7,
        roughness: 0.4,
        transparent: true,
        opacity: 0,
      }),
      pulse: new THREE.MeshBasicMaterial({
        color: "#22c55e",
        transparent: true,
        opacity: 0,
        side: THREE.DoubleSide,
      }),
    };

    return { nodes, streetsGeo, mats };
  }, []);

  // Route tube between two field nodes (drawn during late network
  // phase). Rebuilt on breakpoint change so it tracks the same
  // compression the instanced nodes use.
  const ROUTE_TUBULAR = 64;
  const squash = (v: THREE.Vector3) =>
    new THREE.Vector3(v.x * (isNarrow ? 0.3 : 1), v.y, v.z * (isNarrow ? 0.62 : 1));
  const routeGeo = useMemo(() => {
    const a = squash(nodes[ROUTE_FROM].field);
    const b = squash(nodes[ROUTE_TO].field);
    const mid = a.clone().lerp(b, 0.5);
    mid.y += 0.55;
    const curve = new THREE.CatmullRomCurve3([a, mid, b]);
    return new THREE.TubeGeometry(curve, ROUTE_TUBULAR, 0.022, 8, false);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [nodes, isNarrow]);

  const dummy = useRef(new THREE.Object3D());
  const tmp = useRef(new THREE.Vector3());

  useFrame(({ clock }) => {
    const t = clock.elapsedTime;
    const { networkT, networkOut, sportT, finaleT } = sceneState;

    const fieldIn = ss(networkT, 0.1, 0.6);
    const exit = 1 - ss(networkOut, 0.05, 0.85);
    const sportKill = ss(sportT, 0.02, 0.2);
    const finaleIn = ss(finaleT, 0.04, 0.3);
    const finaleOut = ss(finaleT, 0.7, 0.88);

    // Ambient nodes are present from the hero onward; they brighten as
    // the field forms, dissolve on exit, and return for the finale.
    const heroPresence = 0.48 * (1 - ss(networkT, 0.0, 0.15));
    const nodeAlphaBase = Math.max(
      Math.max(heroPresence, ss(networkT, 0.05, 0.35)) * exit * (1 - sportKill),
      finaleIn * (1 - finaleOut)
    );

    const g = groupRef.current;
    const onScreen = nodeAlphaBase > 0.005 || fieldIn * exit > 0.005;
    g.visible = onScreen;
    if (!onScreen) {
      // Html labels render into the DOM outside the canvas, so hiding
      // the group does not hide them. Without this they keep whatever
      // opacity they had when the group went away and bleed into the
      // next section — visible after any jump that skips frames.
      labelRefs.current.forEach((el) => {
        if (el) {
          el.style.opacity = "0";
          el.style.visibility = "hidden";
        }
      });
      return;
    }

    // Node positions. Portrait compresses the field toward the centre
    // so the network reads as a dense cluster rather than a handful of
    // specks scattered past the edges of a narrow frame.
    const fx = layout.mobile ? 0.3 : 1;
    const fz = layout.mobile ? 0.62 : 1;
    const d = dummy.current;
    for (let i = 0; i < TOTAL; i++) {
      const n = nodes[i];
      const w = ss(networkT, 0.1 + n.stagger, 0.52 + n.stagger);
      const q = ss(finaleT, 0.06 + n.stagger * 0.8, 0.5 + n.stagger * 0.8);

      // hero orbit around the mark
      const oa = t * 0.05 * n.speed + i;
      const hx = heroMarkWorld.x + n.shell.x * Math.cos(oa) - n.shell.z * Math.sin(oa);
      const hz = n.shell.x * Math.sin(oa) + n.shell.z * Math.cos(oa);
      const hy = heroMarkWorld.y + n.shell.y + Math.sin(t * n.speed + i * 1.7) * 0.12;

      tmp.current.set(
        THREE.MathUtils.lerp(hx, n.field.x * fx, w),
        THREE.MathUtils.lerp(hy, n.field.y, w),
        THREE.MathUtils.lerp(hz, n.field.z * fz, w)
      );
      // Finale: converge onto the mark's strokes, using whatever scale
      // and height the finale mark settled on for this viewport.
      if (q > 0) {
        const fs = finaleTransform.scale;
        tmp.current.set(
          THREE.MathUtils.lerp(tmp.current.x, n.mark.x * fs, q),
          THREE.MathUtils.lerp(tmp.current.y, n.mark.y * fs + finaleTransform.y, q),
          THREE.MathUtils.lerp(tmp.current.z, n.mark.z - 0.6, q)
        );
      }

      d.position.copy(tmp.current);
      const isGreen = i >= WHITE_COUNT;
      const s = (isGreen ? 0.062 : 0.046) * (1 + Math.sin(t * 1.4 + i) * 0.07);
      d.scale.setScalar(s);
      d.updateMatrix();
      if (isGreen) {
        greenRef.current.setMatrixAt(i - WHITE_COUNT, d.matrix);
      } else {
        whiteRef.current.setMatrixAt(i, d.matrix);
      }
    }
    whiteRef.current.instanceMatrix.needsUpdate = true;
    greenRef.current.instanceMatrix.needsUpdate = true;

    mats.white.opacity = 0.85 * nodeAlphaBase;
    mats.green.opacity = 0.95 * nodeAlphaBase;

    // field furniture
    const furnitureAlpha = fieldIn * exit * (1 - sportKill) * (1 - ss(finaleT, 0.02, 0.2));
    mats.streets.opacity = 0.16 * furnitureAlpha;
    mats.disc.opacity = 0.5 * furnitureAlpha;

    // route + pulse
    const routeT = ss(networkT, 0.58, 0.84) * exit * (1 - sportKill) * (1 - ss(finaleT, 0.0, 0.1));
    routeRef.current.geometry.setDrawRange(0, Math.floor(routeT * ROUTE_TUBULAR) * 8 * 6);
    mats.route.opacity = routeT > 0.01 ? 0.95 : 0;

    const pulseGate = ss(networkT, 0.55, 0.68) * exit;
    const pulsePhase = (t % 2.4) / 2.4;
    pulseRef.current.scale.setScalar(0.25 + pulsePhase * 1.15);
    mats.pulse.opacity = furnitureAlpha * pulseGate * (1 - pulsePhase) * 0.5;

    // labels
    const labelIn =
      ss(networkT, 0.5, 0.72) * exit * (1 - ss(sportT, 0.005, 0.06)) * (1 - ss(finaleT, 0.0, 0.06));
    labelRefs.current.forEach((el, li) => {
      if (!el) return;
      const stag = Math.max(0, labelIn - li * 0.08) / Math.max(0.001, 1 - li * 0.08);
      const o = Math.min(1, stag * 1.4);
      el.style.opacity = o.toFixed(3);
      el.style.visibility = o > 0.02 ? "visible" : "hidden";
      el.style.transform = `translateY(${(1 - o) * 8}px)`;
    });
  });

  return (
    <group ref={groupRef}>
      <instancedMesh ref={whiteRef} args={[undefined, undefined, WHITE_COUNT]} material={mats.white} frustumCulled={false}>
        <sphereGeometry args={[1, 14, 14]} />
      </instancedMesh>
      <instancedMesh ref={greenRef} args={[undefined, undefined, GREEN_COUNT]} material={mats.green} frustumCulled={false}>
        <sphereGeometry args={[1, 14, 14]} />
      </instancedMesh>

      <lineSegments ref={streetsRef} geometry={streetsGeo} material={mats.streets} />

      <mesh ref={discRef} material={mats.disc} rotation-x={-Math.PI / 2} position={[0, FIELD_Y - 0.05, 0]}>
        <circleGeometry args={[11.5, 48]} />
      </mesh>

      <mesh ref={routeRef} geometry={routeGeo} material={mats.route} />

      <mesh
        ref={pulseRef}
        material={mats.pulse}
        rotation-x={-Math.PI / 2}
        position={[
          nodes[ROUTE_TO].field.x * (isNarrow ? 0.3 : 1),
          FIELD_Y + 0.02,
          nodes[ROUTE_TO].field.z * (isNarrow ? 0.62 : 1),
        ]}
      >
        <ringGeometry args={[0.88, 0.95, 40]} />
      </mesh>

      {LABELS.map((l, li) => (
        <Html
          key={l.text}
          position={[
            nodes[l.node].field.x * (isNarrow ? 0.3 : 1),
            FIELD_Y + 0.34,
            nodes[l.node].field.z * (isNarrow ? 0.62 : 1),
          ]}
          center
          zIndexRange={[10, 0]}
          wrapperClass={styles.labelWrapper}
        >
          <div
            ref={(el) => {
              labelRefs.current[li] = el;
            }}
            className={`${styles.label} ${l.green ? styles.labelGreen : ""}`}
            style={{ opacity: 0, visibility: "hidden" }}
          >
            {isNarrow ? l.short : l.text}
          </div>
        </Html>
      ))}
    </group>
  );
}
