// Kiln trial (#2364): the power plant against concept v6.
// Dimensions from assets/models/facilities/power_plant/program.yaml (draft 2). Site frame is x east, y up, z with the
// front toward -z; kiln is +X forward, +Y up, +Z right, so a site point (x, y, z) sits at kiln (x, y, -z).
const meta = { name: 'Power plant', role: 'building' };

const K = (x, y, z) => [x, y, -z];
const COL = {
  concrete: 0x7d8286, concreteDark: 0x62676b, concreteLight: 0x8f9498, steel: 0x3f4448, steelDark: 0x2a2e31,
  amber: 0xf2a21f, hazard: 0xd9a21a, sub: 0xd9741f, grille: 0x24282b,
};

async function build() {
  const root = createRoot('PowerPlant');
  const m = {
    concrete: gameMaterial(COL.concrete, { roughness: 0.92, metalness: 0.0, name: 'concrete' }),
    concreteDark: gameMaterial(COL.concreteDark, { roughness: 0.92, metalness: 0.0, name: 'concrete_dark' }),
    concreteLight: gameMaterial(COL.concreteLight, { roughness: 0.9, metalness: 0.0, name: 'concrete_light' }),
    steel: gameMaterial(COL.steel, { roughness: 0.6, metalness: 0.5, name: 'steel' }),
    steelDark: gameMaterial(COL.steelDark, { roughness: 0.6, metalness: 0.5, name: 'steel_dark' }),
    grille: gameMaterial(COL.grille, { roughness: 0.7, metalness: 0.4, name: 'grille' }),
    amber: gameMaterial(COL.amber, { emissive: COL.amber, emissiveIntensity: 2.0, name: 'lamp_amber' }),
    hazard: gameMaterial(COL.hazard, { roughness: 0.7, name: 'hazard' }),
    sub: gameMaterial(COL.sub, { roughness: 0.6, metalness: 0.1, name: 'sub_hull' }),
  };
  // A site-frame box: x0..x1, z0..z1, y0..y1.
  const box = (name, x0, x1, z0, z1, y0, y1, mat, parent = root) =>
    createPart(name, boxGeo(x1 - x0, y1 - y0, z1 - z0), mat, { position: K((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), parent });
  const cyl = (name, x, z, y0, y1, rTop, rBot, seg, mat, parent = root) =>
    createPart(name, cylinderGeo(rTop, rBot, y1 - y0, seg), mat, { position: K(x, (y0 + y1) / 2, z), parent });

  // ---- Hall: walls 22 x 14, half-sunk (base -1.5) up to the roof's underside at 7.8.
  const hall = createPivot('Hall', [0, 0, 0], root);
  const H = { x0: -11, x1: 11, z0: -7, z1: 7, y0: -1.5, y1: 7.8 };
  box('HallWalls', H.x0, H.x1, H.z0, H.z1, H.y0, H.y1, m.concrete, hall);
  // Pilasters with flared feet, about every 4 m round all four walls (corners included).
  const PW = 1.1, PD = 0.5;
  const rect = (a, b) => [[-a, -b], [a, -b], [a, b], [-a, b]];
  const footNS = await extrudeProfile(rect((PW + 0.5) / 2, (PD + 0.35) / 2), { depth: 1.0, axis: 'y', taper: 0.62 });
  const footEW = await extrudeProfile(rect((PD + 0.35) / 2, (PW + 0.5) / 2), { depth: 1.0, axis: 'y', taper: 0.62 });
  const pil = (name, x, z, nx, nz) => {
    const w = nz !== 0 ? [PW, PD] : [PD, PW];     // [size x, size z]
    const cx = x + nx * PD / 2, cz = z + nz * PD / 2;
    box(name, cx - w[0] / 2, cx + w[0] / 2, cz - w[1] / 2, cz + w[1] / 2, 0.0, H.y1 - 0.9, m.concreteLight, hall);
    const fx = x + nx * (PD + 0.35) / 2, fz = z + nz * (PD + 0.35) / 2;
    createPart(name + 'Foot', nz !== 0 ? footNS : footEW, m.concreteLight, { position: K(fx, 0.5, fz), parent: hall });
  };
  const xs = [-11, -6.6, -2.4, 2.4, 6.6, 11], zs = [-7, -2.4, 2.4, 7];
  xs.forEach((x, i) => { pil(`PilS${i}`, x, H.z0, 0, -1); pil(`PilN${i}`, x, H.z1, 0, 1); });
  zs.slice(1, -1).forEach((z, i) => { pil(`PilW${i}`, H.x0, z, -1, 0); pil(`PilE${i}`, H.x1, z, 1, 0); });
  // Recessed wall panels between pilasters on the front: darker inset lines (cheap, reads as cast panels).
  for (let i = 0; i < xs.length - 1; i++) {
    const xm = (xs[i] + xs[i + 1]) / 2;
    box(`FrontSeam${i}`, xm - 0.06, xm + 0.06, H.z0 - 0.04, H.z0, 0.2, 7.0, m.concreteDark, hall);
  }

  // ---- Roof slab 25 x 17 with a fascia, and the corbels under the 1.5 m overhang.
  const roof = createPivot('Roof', [0, 0, 0], root);
  box('RoofSlab', -12.5, 12.5, -8.5, 8.5, 7.8, 8.5, m.concrete, roof);
  box('Fascia', -12.6, 12.6, -8.6, 8.6, 8.05, 8.35, m.concreteLight, roof);
  box('Parapet', -12.5, 12.5, -8.5, 8.5, 8.5, 8.62, m.concreteDark, roof);
  // A corbel: a triangular bracket from the wall up and out to the slab's edge, 1.5 m deep and 1.1 m tall.
  const corbelGeo = await extrudeProfile([[0, 0], [-1.5, 0], [-1.5, -0.3], [-0.35, -1.45], [0, -1.6]], { depth: 0.32, axis: 'x' });
  // On axis x the profile's u runs to -z, so u = -1.45 is 1.45 m out along +Z (kiln): the bracket juts out to +Z.
  const corbel = (name, x, z, rotY) => createPart(name, corbelGeo, m.concreteLight, { position: K(x, 7.8, z), rotation: [0, rotY, 0], parent: roof });
  for (let x = -10.4, i = 0; x <= 10.41; x += 1.3, i++) {
    corbel(`CorbelS${i}`, x, H.z0, 0);      // site -z is kiln +Z
    corbel(`CorbelN${i}`, x, H.z1, 180);
  }
  for (let z = -5.85, i = 0; z <= 5.86; z += 1.3, i++) {
    corbel(`CorbelE${i}`, H.x1, z, 90);     // +Z rotated +90 about Y points to +X
    corbel(`CorbelW${i}`, H.x0, z, -90);
  }

  // ---- Containment: a fluted drum on a base ring, a cornice, and a two-tier stepped dome. Site (-4, 0), r 6.
  const cont = createPivot('Containment', K(-4, 0, 0), root);
  const ring = (name, y0, y1, rTop, rBot, mat, seg = 48) => createPart(name, cylinderGeo(rTop, rBot, y1 - y0, seg), mat, { position: [0, (y0 + y1) / 2, 0], parent: cont });
  ring('BaseRing', 8.5, 9.3, 6.35, 6.55, m.concreteLight);
  ring('Drum', 9.3, 14.6, 5.75, 5.75, m.concrete);
  const RIBS = 28;
  const ribGeo = boxGeo(0.55, 14.6 - 9.3, 0.5);
  for (let i = 0; i < RIBS; i++) {
    const a = (i / RIBS) * Math.PI * 2;
    createPart(`Rib${i}`, ribGeo, m.concreteLight,
      { position: [Math.cos(a) * 5.95, (9.3 + 14.6) / 2, Math.sin(a) * 5.95], rotation: [0, -a * 180 / Math.PI, 0], parent: cont });
  }
  ring('Cornice', 14.6, 15.2, 6.4, 6.2, m.concreteLight);
  ring('DomeStep1', 15.2, 15.5, 5.6, 5.9, m.concreteDark);
  ring('DomeTier1', 15.5, 16.4, 4.7, 5.5, m.concrete);
  ring('DomeStep2', 16.4, 16.65, 4.2, 4.7, m.concreteDark);
  const cap = await revolveProfile([[0, 0], [4.15, 0], [3.9, 0.45], [3.3, 0.85], [2.3, 1.15], [1.1, 1.3], [0, 1.33]], { segments: 48 });
  createPart('DomeCap', cap, m.concrete, { position: [0, 16.65, 0], parent: cont });

  // ---- Vent stack with its amber lamp ring, and the diagonal brace to the roof.
  const stack = createPivot('VentStack', [0, 0, 0], root);
  cyl('Stack', 7, 3, 8.5, 20.5, 1.0, 1.05, 24, m.concrete, stack);
  cyl('StackFoot', 7, 3, 8.5, 9.2, 1.35, 1.45, 24, m.concreteLight, stack);
  cyl('StackBand', 7, 3, 15.0, 15.35, 1.12, 1.12, 24, m.concreteLight, stack);
  cyl('StackLamp', 7, 3, 20.1, 20.4, 1.12, 1.12, 24, m.amber, stack);
  cyl('StackCap', 7, 3, 20.4, 20.75, 1.45, 1.3, 24, m.steelDark, stack);
  const braceA = K(7, 15.2, 3), braceB = K(9.6, 8.6, -1.2);
  const d = [braceB[0] - braceA[0], braceB[1] - braceA[1], braceB[2] - braceA[2]];
  const mid = [(braceA[0] + braceB[0]) / 2, (braceA[1] + braceB[1]) / 2, (braceA[2] + braceB[2]) / 2];
  createPart('StackBrace', cylinderOnAxis(mid, d, 0.22, Math.hypot(...d), { segments: 8 }), m.steel, { parent: stack });
  const braceC = K(9.6, 8.6, 6.0);
  const d2 = [braceC[0] - braceA[0], braceC[1] - braceA[1], braceC[2] - braceA[2]];
  const mid2 = [(braceA[0] + braceC[0]) / 2, (braceA[1] + braceC[1]) / 2, (braceA[2] + braceC[2]) / 2];
  createPart('StackBrace2', cylinderOnAxis(mid2, d2, 0.22, Math.hypot(...d2), { segments: 8 }), m.steel, { parent: stack });

  // ---- Intake (east) and outfall (west): grilled boxes.
  const sides = createPivot('IntakeOutfall', [0, 0, 0], root);
  box('Intake', 11, 13.5, -3, 3, 0, 3.0, m.concreteDark, sides);
  for (let i = 0; i < 9; i++) {
    const z = -2.4 + i * 0.6;
    box(`IntakeBar${i}`, 13.5, 13.62, z - 0.06, z + 0.06, 0.3, 2.7, m.grille, sides);
  }
  box('Outfall', -13.5, -11, 1, 5, 0, 2.0, m.concreteDark, sides);
  box('OutfallMouth', -13.62, -13.5, 1.4, 4.6, 0.3, 1.7, m.grille, sides);
  for (let i = 0; i < 7; i++) {
    const z = 1.6 + i * 0.47;
    box(`OutfallBar${i}`, -13.7, -13.6, z - 0.05, z + 0.05, 0.3, 1.7, m.steel, sides);
  }

  // ---- Switchyard annex at the back with its two hub glands and cable stubs.
  const annex = createPivot('Annex', [0, 0, 0], root);
  box('Annex', -5, 5, 7, 10.5, -1.0, 2.6, m.concrete, annex);
  box('AnnexCap', -5.2, 5.2, 6.9, 10.7, 2.6, 2.85, m.concreteLight, annex);
  for (const [i, gx] of [[1, -2], [2, 2]]) {
    createPart(`Gland${i}`, cylinderOnAxis(K(gx, 0.6, 10.9), [0, 0, -1], 0.52, 0.8, { segments: 16 }), m.steelDark, { parent: annex });
    // The hub cable runs off along the seabed toward its far end, (-30, 90) or (30, 90) in the site frame.
    const pts = [[gx, 0.6, 11.3], [gx * 1.6, 0.25, 14], [gx * 4, 0.25, 24], [gx * 8.5, 0.25, 40]].map((q) => K(...q));
    createPart(`Cable${i}`, pipeAlongPath(pts, 0.17, { bendRadius: 2.0, tubularSegments: 48, radialSegments: 10 }), m.steelDark, { parent: annex });
  }

  // ---- Front: personnel hatch, breaker-bay hatch, readout, each with amber lamps.
  const front = createPivot('Front', [0, 0, 0], root);
  const zf = H.z0;
  box('PlantHatchFrame', -6.0, -4.0, zf - 0.18, zf, 0.1, 2.2, m.concreteLight, front);
  box('PlantHatch', -5.65, -4.35, zf - 0.26, zf - 0.18, 0.25, 1.95, m.steel, front);
  box('PlantHatchLamp', -5.15, -4.85, zf - 0.3, zf - 0.18, 2.3, 2.5, m.amber, front);
  box('BreakerHatchFrame', 4.0, 6.0, zf - 0.18, zf, 0.1, 1.9, m.concreteLight, front);
  box('BreakerHatch', 4.25, 5.75, zf - 0.26, zf - 0.18, 0.25, 1.7, m.steel, front);
  box('BreakerHatchStripe', 4.25, 5.75, zf - 0.28, zf - 0.26, 1.45, 1.6, m.hazard, front);
  box('BreakerLamp', 4.85, 5.15, zf - 0.3, zf - 0.18, 2.0, 2.2, m.amber, front);
  box('ReadoutPanel', -8.45, -7.55, zf - 0.15, zf, 0.65, 1.6, m.steelDark, front);
  box('ReadoutLampA', -8.3, -8.1, zf - 0.2, zf - 0.15, 1.3, 1.45, m.amber, front);
  box('ReadoutLampB', -7.9, -7.7, zf - 0.2, zf - 0.15, 1.3, 1.45, m.amber, front);
  box('ReadoutSlot', -8.3, -7.7, zf - 0.19, zf - 0.15, 0.85, 1.05, m.hazard, front);
  // The cable from the hall to the access cube.
  box('CubeLink', 1.25, 1.55, -11.5, -7, 0.0, 0.3, m.steelDark, front);

  // ---- Marker mast with its strobe on the roof's front-east corner.
  const mast = createPivot('MarkerMast', [0, 0, 0], root);
  cyl('Mast', 9.6, -6.0, 8.5, 9.0 + 0.0, 0.18, 0.18, 8, m.steel, mast);
  cyl('MastUpper', 9.6, -6.0, 9.0, 10.0, 0.1, 0.12, 8, m.steel, mast);
  cyl('Strobe', 9.6, -6.0, 10.0, 10.4, 0.3, 0.3, 12, m.amber, mast);

  // ---- Context: the access cube (included at site z -13) and the sub docked on its saddle.
  const cube = createPivot('AccessCube', K(0, 0, -13.0), root);
  const cbox = (name, x0, x1, z0, z1, y0, y1, mat) =>
    createPart(name, boxGeo(x1 - x0, y1 - y0, z1 - z0), mat, { position: K((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), parent: cube });
  cbox('Plinth', -2.6, 3.9, -2.1, 2.1, 0, 0.5, m.concreteDark);
  cbox('Chamber', -2, 2, -1.5, 1.5, 0.5, 3.5, m.concrete);
  cbox('Lock', 2, 3.5, -1, 1, 0.5, 3.0, m.concrete);
  cbox('LockDoor', 3.5, 3.58, -0.55, 0.55, 0.7, 2.4, m.steel);
  cbox('LockLamp', 3.5, 3.62, -0.15, 0.15, 2.55, 2.75, m.amber);
  cbox('Saddle', -1.6, 1.6, -1.2, 1.2, 3.5, 3.85, m.steelDark);
  createPart('WorkLight', cylinderGeo(0.08, 0.08, 1.6, 8), m.steel, { position: K(3.6, 1.3, -1.8), parent: cube });
  createPart('WorkLightHead', boxGeo(0.3, 0.2, 0.3), m.amber, { position: K(3.6, 2.2, -1.8), parent: cube });
  // Sub: 10 m long along x, 3.8 wide, 3 tall, with a 1.5 m tower; a stretched sphere hull.
  const sub = createPivot('Sub', K(0, 3.85 + 1.5, 0), cube);
  createPart('SubHull', sphereGeo(1, 24, 14), m.sub, { position: [0, 0, 0], scale: [5.0, 1.5, 1.9], parent: sub });
  createPart('SubTower', boxGeo(1.4, 1.5, 1.2), m.sub, { position: [0.6, 1.9, 0], parent: sub });
  createPart('SubFin', boxGeo(1.2, 1.6, 0.12), m.sub, { position: [-4.6, 0.6, 0], parent: sub });

  // ---- A seabed patch for the comparison shot (not part of the asset).
  createPart('Seabed', boxGeo(120, 0.2, 120), gameMaterial(0x3c4237, { roughness: 1.0, name: 'seabed' }), { position: [0, -0.1, 0], parent: root });
  return root;
}
