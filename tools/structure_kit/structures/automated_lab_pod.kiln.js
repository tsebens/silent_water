// The automated lab's pod (#2429), from the site's program (assets/models/facilities/automated_lab/program.yaml) and
// its concept: a low armoured gable of cast concrete, 2.4 x 1.8 m and 1.25 m to its ridge, standing on the lab's
// plinth (y 0.3). Its armour is steel: six trawl bands over both faces, a row of chevron slats along the ridge, a
// frame round each of the six module bays, and the carousel and power cell housings on the gable ends.
// In the game's site frame (x east, y up, the front toward -z). The science modules, the two service hatches, the
// masts and the cables are the site scene's.
const meta = { name: 'Automated lab pod' };

// @structure-kit

async function build() {
  const root = createRoot('AutomatedLabPod');
  const kit = structureKit(root);
  const X0 = -1.2, X1 = 1.2, HZ = 0.9, Y0 = 0.3, EAVE = 0.65, RIDGE = 1.55;
  const STEEL = 'infra_metal';

  // A closed solid between two rings of points (the kit has no gable): triangles wound outward by signed volume.
  const sub = (p, q) => [p[0] - q[0], p[1] - q[1], p[2] - q[2]];
  const cross = (p, q) => [p[1] * q[2] - p[2] * q[1], p[2] * q[0] - p[0] * q[2], p[0] * q[1] - p[1] * q[0]];
  const dot = (p, q) => p[0] * q[0] + p[1] * q[1] + p[2] * q[2];
  function solid(parent, name, role, A, B) {
    const ts = [], n = A.length;
    for (let k = 0; k < n; k++) {
      const k1 = (k + 1) % n;
      ts.push([A[k], A[k1], B[k1]], [A[k], B[k1], B[k]]);
    }
    for (let k = 1; k < n - 1; k++) ts.push([A[0], A[k + 1], A[k]], [B[0], B[k], B[k + 1]]);
    let vol = 0;
    for (const [p, q, r] of ts) vol += dot(sub(p, A[0]), cross(sub(q, A[0]), sub(r, A[0])));
    const flat = [];
    for (const [p, q, r] of ts) flat.push(...p, ...(vol < 0 ? r : q), ...(vol < 0 ? q : r));
    const geo = new THREE.BufferGeometry();
    geo.setAttribute('position', new THREE.Float32BufferAttribute(flat, 3));
    geo.computeVertexNormals();
    createPart(`${name}_${role}`, geo, kit.mat(role), { parent });
  }
  // A prism along x with the cross-section `profile` ([z, y] points, convex).
  const along = (parent, name, role, x0, x1, profile) =>
    solid(parent, name, role, profile.map(([z, y]) => [x0, y, z]), profile.map(([z, y]) => [x1, y, z]));
  const gable = (grow) => [[-HZ - grow, Y0], [HZ + grow, Y0], [HZ + grow, EAVE + grow], [0, RIDGE + grow * Math.SQRT2], [-HZ - grow, EAVE + grow]];

  // ---- The body: cast concrete.
  const body = kit.group('Body');
  along(body, 'Body', 'concrete', X0, X1, gable(0));

  // ---- Trawl bands: steel straps over both faces, between the bays and at the ends.
  const bands = kit.group('Bands');
  [-1.1, -0.75, -0.25, 0.25, 0.75, 1.1].forEach((x, i) => along(bands, `Band${i + 1}`, STEEL, x - 0.025, x + 0.025, gable(0.045)));

  // ---- Ridge slats: thirteen steel chevrons across the crest.
  const ridge = kit.group('Ridge');
  for (let k = -6; k <= 6; k++) {
    const x = k * 0.15, ya = RIDGE - 0.25, rise = 0.07;
    for (const s of [-1, 1]) {
      along(ridge, `Slat${k + 7}${s < 0 ? 'S' : 'N'}`, STEEL, x - 0.035, x + 0.035,
        [[s * 0.25, ya - 0.02], [0, RIDGE - 0.02], [0, RIDGE + rise], [s * 0.25, ya + rise]]);
    }
  }

  // ---- Module bays: a steel frame on the face round each module, three per face at z = +-0.45.
  const bays = kit.group('Bays');
  const S2 = Math.SQRT1_2;
  let bay = 0;
  for (const side of [-1, 1]) {
    for (const x of [-0.5, 0, 0.5]) {
      bay += 1;
      const c = [x, RIDGE - 0.45, side * 0.45], up = [0, S2, -side * S2], out = [0, S2, side * S2];
      const at = (a, b, w) => [c[0] + a, c[1] + up[1] * b + out[1] * w, c[2] + up[2] * b + out[2] * w];
      const bar = (name, a0, a1, b0, b1) => solid(bays, `Bay${bay}_${name}`, STEEL,
        [at(a0, b0, -0.02), at(a1, b0, -0.02), at(a1, b1, -0.02), at(a0, b1, -0.02)],
        [at(a0, b0, 0.022), at(a1, b0, 0.022), at(a1, b1, 0.022), at(a0, b1, 0.022)]);
      bar('Top', -0.205, 0.205, 0.12, 0.175);
      bar('Bottom', -0.205, 0.205, -0.175, -0.12);
      bar('Left', -0.205, -0.15, -0.12, 0.12);
      bar('Right', 0.15, 0.205, -0.12, 0.12);
    }
  }

  // ---- Housings on the gable ends: the sample carousel (east) and the power cell (west), steel boxes.
  kit.mass('Carousel', { x0: 1.15, x1: 1.45, z0: -0.4, z1: 0.4, y0: Y0, y1: 1.2 }, { chamfer: 0.02, role: 'infra_metal_light', floor: Y0 });
  kit.mass('CellHousing', { x0: -1.45, x1: -1.15, z0: -0.4, z1: 0.4, y0: Y0, y1: 1.1 }, { chamfer: 0.02, role: 'infra_metal_light', floor: Y0 });

  kit.report();
  return root;
}
