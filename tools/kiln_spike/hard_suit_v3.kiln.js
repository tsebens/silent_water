// Spike: the full hard suit from assets/models/concepts/equipment/hard_suit/concept/hard_suit_turnaround.png.
// Metres; +X forward, +Y up, +Z right. Heights read off the turnaround at 333 px per metre (suit 2.05 m tall).
const meta = { name: 'Hard suit', role: 'prop' };

const C = { grey: 0x70757a, greyDark: 0x555a5f, greyLight: 0x8a8f94, rubber: 0x17181a, orange: 0xd9741f,
            blue: 0x1f6fe0, marking: 0xc9ccd0, visor: 0x04060a, lamp: 0xf2f6ff };

// Key dimensions
const HELMET = { c: [0.02, 1.815, 0], r: 0.24 };
const SHOULDER = [0.0, 1.50, 0.36], ELBOW = [0.02, 1.17, 0.46], WRIST = [0.06, 0.95, 0.50], HAND_END = [0.08, 0.74, 0.50];
const HIP = [0.0, 0.86, 0.175], KNEE = [0.03, 0.53, 0.205], ANKLE = [0.0, 0.16, 0.215];
const ARM_R = { upper: 0.112, fore0: 0.108, fore1: 0.094 };
const LEG_R = { thigh0: 0.158, thigh1: 0.138, shin0: 0.138, shin1: 0.122 };
const PACK = { c: [-0.31, 1.50, 0], size: [0.22, 0.52, 0.36] };

const add = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const lerp = (a, b, t) => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
const len = (a) => Math.hypot(a[0], a[1], a[2]);
const side = (p, s) => [p[0], p[1], p[2] * s];

async function build() {
  const root = createRoot('HardSuit');
  const m = {};
  for (const [k, v] of Object.entries(C)) m[k] = gameMaterial(v, { roughness: 0.7, metalness: 0.1, flatShading: false, name: k });
  m.rubber = gameMaterial(C.rubber, { roughness: 0.9, metalness: 0.0, flatShading: false, name: 'rubber' });
  m.visor = gameMaterial(C.visor, { roughness: 0.08, metalness: 0.6, flatShading: false, name: 'visor' });
  m.lamp = gameMaterial(C.lamp, { emissive: C.lamp, emissiveIntensity: 2.0, flatShading: false, name: 'lamp' });

  // A pivot records its world position, so parts can be given in suit coordinates and still hang off the joint.
  const piv = (name, w, parent) => ({ node: createPivot(name, sub(w, parent ? parent.w : [0, 0, 0]), parent ? parent.node : root), w });
  const ROOT = { node: root, w: [0, 0, 0] };
  const part = (name, geo, mat, w, p = ROOT, opts = {}) => createPart(name, geo, mat, { position: sub(w, p.w), parent: p.node, ...opts });
  const seg = (name, a, b, ra, rb, mat, p = ROOT, segments = 20) => {
    const d = sub(b, a);
    return createPart(name, cylinderOnAxis(sub(lerp(a, b, 0.5), p.w), d, ra, len(d), { radiusTop: rb, segments }), mat, { parent: p.node });
  };
  const band = (name, a, b, t, r, h, mat, p) => {            // a short collar round the limb a->b at fraction t
    const d = sub(b, a);
    return createPart(name, cylinderOnAxis(sub(lerp(a, b, t), p.w), d, r, h, { segments: 20 }), mat, { parent: p.node });
  };
  const ball = (name, w, r, mat, p = ROOT, scale) => part(name, sphereGeo(r, 20, 14), mat, w, p, scale ? { scale } : {});

  // ---- Torso
  const torso = piv('Torso', [0, 1.2, 0]);
  ball('Chest', [0, 1.33, 0], 1, m.grey, torso, [0.23, 0.27, 0.31]);
  ball('Belly', [0.01, 1.06, 0], 1, m.grey, torso, [0.225, 0.23, 0.295]);
  ball('Pelvis', [0, 0.9, 0], 1, m.grey, torso, [0.2, 0.17, 0.285]);
  part('Harness', torusGeo(0.2, 0.018, 8, 32), m.rubber, [0.0, 0.88, 0], torso, { rotation: [0, 90, 0], scale: [1.35, 0.62, 1.05] });
  part('ChestPlate', await roundedBoxGeo(0.09, 0.25, 0.37, 0.035), m.greyLight, [0.185, 1.41, 0], torso);
  part('BellyPlate', await roundedBoxGeo(0.07, 0.17, 0.27, 0.03), m.grey, [0.185, 1.13, 0], torso);
  part('NeckRing', torusGeo(0.175, 0.04, 10, 28), m.greyDark, [0.01, 1.62, 0], torso, { rotation: [90, 0, 0] });
  part('WaistBelt', torusGeo(0.245, 0.022, 8, 32), m.rubber, [0.005, 0.975, 0], torso, { rotation: [90, 0, 0], scale: [0.86, 1.1, 1] });
  for (const s of [1, -1]) {
    const n = s > 0 ? 'R' : 'L';
    part(`Pauldron${n}`, await roundedBoxGeo(0.28, 0.2, 0.15, 0.06), m.greyLight, [0, 1.545, 0.385 * s], torso, { rotation: [32 * s, 0, 0] });
    part(`PauldronCap${n}`, await roundedBoxGeo(0.24, 0.07, 0.2, 0.03), m.grey, [0, 1.635, 0.31 * s], torso, { rotation: [14 * s, 0, 0] });
    // breathing hoses, helmet base to the chest
    createPart(`NeckHose${n}`, pipeAlongPath([[0.10, 1.66, 0.15 * s], [0.17, 1.60, 0.21 * s], [0.20, 1.50, 0.20 * s], [0.225, 1.42, 0.135 * s]].map((q) => sub(q, torso.w)),
      0.028, { bendRadius: 0.06, tubularSegments: 28, radialSegments: 10 }), m.rubber, { parent: torso.node });
    // belly hoses, front ports round the flank to the pack
    part(`HosePort${n}`, torusGeo(0.04, 0.014, 8, 16), m.orange, [0.232, 1.235, 0.075 * s], torso, { rotation: [0, 90, 0] });
    part(`ChestPort${n}`, torusGeo(0.034, 0.012, 8, 16), m.orange, [0.232, 1.36, 0.135 * s], torso, { rotation: [0, 90, 0] });
    createPart(`BellyHose${n}`, pipeAlongPath([[0.225, 1.235, 0.075 * s], [0.30, 1.17, 0.13 * s], [0.25, 1.09, 0.27 * s], [0.02, 1.10, 0.335 * s], [-0.17, 1.18, 0.25 * s], [-0.24, 1.28, 0.16 * s]].map((q) => sub(q, torso.w)),
      0.03, { bendRadius: 0.09, tubularSegments: 40, radialSegments: 10 }), m.rubber, { parent: torso.node });
    beamBetween(`HipStrap${n}`, sub([0.2, 1.0, 0.16 * s], torso.w), sub([0.19, 0.9, 0.075 * s], torso.w), 0.014, m.orange, { parent: torso.node });
  }
  // chest vents and the crew number "04" (seven-segment bars; read from the front, viewer's left is +Z)
  for (let i = 0; i < 3; i++) part(`Vent${i}`, boxGeo(0.008, 0.008, 0.04), m.rubber, [0.232, 1.46 + i * 0.016, -0.125], torso);
  const SEG = { a: [0, 1, 0], g: [0, 0, 0], d: [0, -1, 0], f: [1, 0.5, 1], b: [-1, 0.5, 1], e: [1, -0.5, 1], c: [-1, -0.5, 1] };
  const digit = (name, segs, y0, z0, w = 0.05, h = 0.095, t = 0.013) => {
    for (const k of segs) {
      const [zs, ys, vert] = SEG[k];
      part(`${name}_${k}`, vert ? boxGeo(0.006, h / 2, t) : boxGeo(0.006, t, w), m.marking, [0.2315, y0 + ys * h / 2, z0 + zs * w / 2], torso);
    }
  };
  digit('Num0', 'abcdef', 1.41, 0.04);
  digit('Num4', 'fgbc', 1.41, -0.04);

  // ---- Helmet
  const head = piv('Head', [0.01, 1.64, 0], torso);
  ball('HelmetShell', HELMET.c, HELMET.r, m.grey, head, [1.0, 1.03, 1.0]);
  for (let i = -1; i <= 1; i++)                                    // the ribs over the crown
    part(`CrownRib${i + 1}`, torusGeo(HELMET.r * 0.975, 0.016, 8, 28), m.greyDark, add(HELMET.c, [-0.02, 0.0, 0]), head, { rotation: [0, 0, 0], scale: [1, 1.03, 1], position: sub(add(HELMET.c, [-0.02, 0, i * 0.075]), head.w) });
  ball('Visor', [0.125, 1.805, 0], 0.178, m.visor, head, [0.9, 1.0, 1.0]);
  part('VisorRim', torusGeo(0.16, 0.024, 10, 28), m.greyDark, [0.205, 1.805, 0], head, { rotation: [0, 90, 0] });
  part('TopLightBar', await roundedBoxGeo(0.07, 0.045, 0.17, 0.015), m.greyDark, [0.15, 2.01, 0], head, { rotation: [0, 0, -25] });
  for (const s of [1, -1]) {
    const n = s > 0 ? 'R' : 'L';
    part(`LightPod${n}`, await roundedBoxGeo(0.08, 0.13, 0.05, 0.018), m.greyDark, [0.13, 1.825, 0.25 * s], head);
    ball(`PodLampTop${n}`, [0.172, 1.855, 0.255 * s], 0.017, m.lamp, head);
    ball(`PodLampBottom${n}`, [0.172, 1.8, 0.255 * s], 0.017, m.lamp, head);
    ball(`TopLamp${n}`, [0.185, 2.0, 0.05 * s], 0.015, m.lamp, head);
  }

  // ---- Backpack
  const pack = piv('Backpack', PACK.c, torso);
  part('PackBody', await roundedBoxGeo(...PACK.size, 0.04), m.grey, PACK.c, pack);
  part('PackTop', await roundedBoxGeo(0.16, 0.09, 0.27, 0.025), m.greyDark, [-0.30, 1.79, 0], pack);
  part('PackSpine', await roundedBoxGeo(0.03, 0.4, 0.09, 0.012), m.greyLight, [-0.425, 1.5, 0], pack);
  part('PackVent', boxGeo(0.012, 0.05, 0.06), m.rubber, [-0.442, 1.36, 0], pack);
  for (const s of [1, -1]) {
    const n = s > 0 ? 'R' : 'L';
    part(`PackStrap${n}`, await roundedBoxGeo(0.03, 0.21, 0.06, 0.012), m.orange, [-0.42, 1.645, 0.1 * s], pack);
    part(`PackPanel${n}`, await roundedBoxGeo(0.03, 0.13, 0.1, 0.012), m.orange, [-0.42, 1.42, 0.115 * s], pack);
    part(`PackSidePanel${n}`, await roundedBoxGeo(0.13, 0.17, 0.03, 0.012), m.orange, [-0.31, 1.40, 0.18 * s], pack);
    part(`PackGauge${n}`, boxGeo(0.03, 0.06, 0.012), m.blue, [-0.29, 1.62, 0.181 * s], pack);
    const noz = [-0.37, 1.16, 0.1 * s], dir = [-0.28, -1, 0];
    createPart(`NozzleNeck${n}`, cylinderOnAxis(sub(add(noz, [0.03, 0.09, 0]), pack.w), dir, 0.062, 0.1, { segments: 18 }), m.greyDark, { parent: pack.node });
    createPart(`Nozzle${n}`, cylinderOnAxis(sub(noz, pack.w), dir, 0.066, 0.15, { radiusTop: 0.092, segments: 20 }), m.rubber, { parent: pack.node });
  }

  // ---- Arms and legs
  for (const s of [1, -1]) {
    const n = s > 0 ? 'R' : 'L';
    const S = side(SHOULDER, s), E = side(ELBOW, s), Wr = side(WRIST, s), He = side(HAND_END, s);
    const sh = piv(`Shoulder${n}`, S, torso);
    ball(`ShoulderJoint${n}`, S, 0.13, m.greyDark, sh);
    seg(`UpperArm${n}`, lerp(S, E, 0.12), lerp(S, E, 0.86), ARM_R.upper, ARM_R.upper * 0.96, m.grey, sh);
    band(`IdentityBand${n}`, S, E, 0.42, ARM_R.upper + 0.008, 0.1, m.blue, sh);
    const el = piv(`Elbow${n}`, E, sh);
    ball(`ElbowJoint${n}`, E, 0.112, m.rubber, el);
    seg(`Forearm${n}`, lerp(E, Wr, 0.18), lerp(E, Wr, 0.95), ARM_R.fore0, ARM_R.fore1, m.grey, el);
    band(`ForearmPlate${n}`, E, Wr, 0.5, ARM_R.fore0 + 0.006, 0.1, m.greyLight, el);
    band(`Cuff${n}`, E, Wr, 0.95, 0.108, 0.05, m.greyLight, el);
    const wr = piv(`Wrist${n}`, Wr, el);
    band(`WristSeal${n}`, Wr, He, 0.08, 0.085, 0.035, m.rubber, wr);
    part(`Palm${n}`, await roundedBoxGeo(0.085, 0.13, 0.125, 0.03), m.greyDark, lerp(Wr, He, 0.42), wr);
    for (let f = 0; f < 4; f++) {
      const base = add(lerp(Wr, He, 0.68), [0, 0, (f - 1.5) * 0.031]);
      seg(`Finger${n}${f}`, base, add(base, [0.025, -0.08, 0]), 0.0165, 0.0145, m.greyDark, wr, 8);
    }
    seg(`Thumb${n}`, add(lerp(Wr, He, 0.4), [0.03, 0, -0.03 * s]), add(lerp(Wr, He, 0.62), [0.075, 0, -0.045 * s]), 0.019, 0.016, m.greyDark, wr, 8);

    const H = side(HIP, s), K = side(KNEE, s), A = side(ANKLE, s);
    const hip = piv(`Hip${n}`, H, torso);
    ball(`HipJoint${n}`, H, 0.155, m.grey, hip);
    seg(`Thigh${n}`, lerp(H, K, 0.1), lerp(H, K, 0.9), LEG_R.thigh0, LEG_R.thigh1, m.grey, hip, 22);
    band(`ThighBand${n}`, H, K, 0.3, LEG_R.thigh0 + 0.004, 0.035, m.rubber, hip);
    part(`ThighPlate${n}`, await roundedBoxGeo(0.05, 0.13, 0.13, 0.02), m.greyLight, add(lerp(H, K, 0.5), [0.125, 0, 0.0]), hip);
    const kn = piv(`Knee${n}`, K, hip);
    ball(`KneeJoint${n}`, K, 0.14, m.rubber, kn);
    part(`KneePad${n}`, await roundedBoxGeo(0.09, 0.2, 0.2, 0.04), m.greyLight, add(K, [0.12, 0.0, 0]), kn);
    seg(`Shin${n}`, lerp(K, A, 0.14), lerp(K, A, 0.95), LEG_R.shin0, LEG_R.shin1, m.grey, kn, 22);
    band(`ShinBand${n}`, K, A, 0.56, LEG_R.shin0 - 0.002, 0.03, m.rubber, kn);
    const an = piv(`Ankle${n}`, A, kn);
    band(`AnkleRing${n}`, K, A, 0.985, 0.128, 0.05, m.orange, an);
    part(`Boot${n}`, await roundedBoxGeo(0.4, 0.14, 0.235, 0.05), m.greyDark, [0.06, 0.09, A[2]], an);
    part(`BootSole${n}`, await roundedBoxGeo(0.42, 0.04, 0.25, 0.015), m.rubber, [0.06, 0.02, A[2]], an);
    part(`BootStrap${n}`, await roundedBoxGeo(0.06, 0.07, 0.247, 0.012), m.orange, [0.0, 0.135, A[2]], an);
  }
  return root;
}
