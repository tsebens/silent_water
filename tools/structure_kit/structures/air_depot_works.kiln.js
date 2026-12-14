// The air depot's works (#2425), from the site's program (assets/models/facilities/air_depot/program.yaml, draft 1)
// and its concept (assets/models/concepts/infrastructure/air_depot/concept/air_depot_three_quarter.png): the tank
// yard (a plinth, two tall domed bottles in cradles, the valve house with its bolted station, the charger) and, in
// front of it, the docking gantry (four legs, the arm with a shaft through it for the collar, the transfer chamber
// above) with the gas main overhead on its post.
// In the game's site frame (x east, y up, the front toward -z). The kit cuts no walls, so the arm is two halves and
// two bridges round the collar's shaft. The hand valves, the gauges, the lit collar ring, the work lights and the
// power cable stub are the site scene's.
const meta = { name: 'Air depot works' };

// @structure-kit

async function build() {
  const root = createRoot('AirDepotWorks');
  const kit = structureKit(root);
  const DECK = 1.0, ARM0 = 7.5, ARM1 = 10.0, LIP = 0.15;

  // ---- Yard plinth: 24 x 14 m, 1 m proud.
  kit.mass('Plinth', { x0: -12, x1: 12, z0: 0, z1: 14, y0: -0.4, y1: DECK }, { chamfer: 0.1, floor: 0 });

  // ---- Two bottles, 4.4 m across and 7.5 m tall, each in a cradle with two straps and a toothed collar.
  for (const [id, x] of [['W', -6.5], ['E', 6.5]]) {
    const c = { x, z: 9, r: 2.2 };
    kit.drum(`Cradle${id}`, { ...c, r: 2.46, y0: DECK - 0.1, y1: DECK + 0.42 }, { chamfer: 0.08, role: 'concrete_dark', segments: 24, floor: DECK });
    const bottle = kit.drum(`Bottle${id}`, c, { role: 'infra_metal_light', segments: 24, floor: DECK,
      profile: [[2.2, DECK], [2.2, 6.8], [1.95, 7.55], [1.35, 8.15], [0.5, 8.5]] });
    for (const at of [1.8, 5.2]) kit.band(bottle, { at, height: 0.13, out: 0.09, role: 'infra_metal' });
    kit.band(bottle, { at: 4.05, height: 0.9, out: 0.14, chamfer: 0.05 });
    kit.ribsAround(bottle, { count: 24, width: 0.3, depth: 0.26, from: 3.7, to: 4.4 });
    kit.drum(`Neck${id}`, { ...c, r: 0.3, y0: 8.44, y1: 8.82 }, { role: 'infra_metal', segments: 8, floor: 8.44 });
    kit.mass(`Knob${id}`, { x0: x - 0.35, x1: x + 0.35, z0: 8.91, z1: 9.09, y0: 8.74, y1: 8.91 }, { role: 'infra_metal', floor: 8.74 });
  }

  // ---- Valve house: a steel box with a roof plate. Its station faces the gantry: a deep bolted frame round a dark
  // plate, hooded and lit, where the site scene fits two hand valves under three gauges.
  const house = kit.mass('ValveHouse', { x0: -4, x1: 4, z0: 2, z1: 5.5, y0: DECK - 0.1, y1: 4.5 }, { chamfer: 0.08, role: 'infra_metal_light', floor: DECK });
  kit.opening(kit.face(house, 'south'), { kind: 'panel', id: 'station', at: [0, 0.35], size: [2.6, 1.8], proud: 0.34, hood: { out: 0.5, height: 0.2 }, lamp: true });
  kit.roofSlab(house, { overhang: 0.15, thickness: 0.2, chamfer: 0.04, soffit: 'none', fascia: false, role: 'infra_metal' });

  // ---- Charger: a smaller steel box beside it, with the power cell's bay.
  const charger = kit.mass('Charger', { x0: 6, x1: 10, z0: 2, z1: 5, y0: DECK - 0.1, y1: 3.5 }, { chamfer: 0.08, role: 'infra_metal_light', floor: DECK });
  kit.opening(kit.face(charger, 'south'), { kind: 'panel', id: 'power_cell', at: [0, 0.45], size: [1.2, 1.1], proud: 0.34, hood: { out: 0.4, height: 0.18 }, lamp: true });

  // ---- Gantry: four legs on footings, a low tie along each pair.
  const foot = { out: 0.25, height: 0.3, role: 'concrete_dark' };
  for (const [side, x0, x1] of [['W', -8.5, -7], ['E', 7, 8.5]]) {
    kit.mass(`Leg${side}Front`, { x0, x1, z0: -10.5, z1: -9.5, y0: -0.4, y1: ARM0 + 0.05 }, { floor: 0, plinth: foot });
    kit.mass(`Leg${side}Back`, { x0, x1, z0: -6.5, z1: -5.5, y0: -0.4, y1: ARM0 + 0.05 }, { floor: 0, plinth: foot });
    kit.mass(`Tie${side}`, { x0: x0 + 0.15, x1: x1 - 0.15, z0: -9.55, z1: -6.45, y0: 3.5, y1: 3.95 }, { floor: 3.5 });
  }

  // ---- Arm: 18 x 5 m and 2.5 m deep, with a 1.2 m shaft through it where the collar takes the sub's hatch.
  const fin = { at: [-3.9, -2.34, -0.78, 0.78, 2.34, 3.9], width: 0.3, depth: 0.25, from: 0.35, to: 2.25, role: 'concrete_dark' };
  for (const [side, x0, x1] of [['W', -9, -0.6], ['E', 0.6, 9]]) {
    const half = kit.mass(`Arm${side}`, { x0, x1, z0: -10.5, z1: -5.5, y0: ARM0, y1: ARM1 }, { floor: ARM0 });
    kit.ribs(kit.face(half, 'south'), fin);
    for (const wall of ['south', 'north']) kit.lightStrip(kit.face(half, wall), { at: [0, 0.14], length: 6.4, thick: 0.08, proud: 0.03 });
  }
  kit.mass('ArmBridgeFront', { x0: -0.65, x1: 0.65, z0: -10.45, z1: -8.6, y0: ARM0 + 0.05, y1: ARM1 - 0.05 }, { floor: ARM0 });
  kit.mass('ArmBridgeBack', { x0: -0.65, x1: 0.65, z0: -7.4, z1: -5.55, y0: ARM0 + 0.05, y1: ARM1 - 0.05 }, { floor: ARM0 });
  kit.mass('ArmLip', { x0: -9.1, x1: 9.1, z0: -10.6, z1: -5.4, y0: ARM1 - 0.02, y1: ARM1 + LIP }, { role: 'concrete_dark', floor: ARM1 });
  kit.anchor('collar', 'dock', [0, ARM0, -8], { on: 'Arm' });

  // ---- Transfer chamber, on the arm's lip over the shaft: a ribbon window and a lit seam at its foot.
  const chamber = kit.mass('Chamber', { x0: -2.5, x1: 2.5, z0: -10, z1: -6, y0: ARM1 + LIP - 0.02, y1: 13 }, { chamfer: 0.1, floor: ARM1 + LIP });
  const cfront = kit.face(chamber, 'south');
  kit.opening(cfront, { kind: 'window', id: 'chamber', at: [0, 1.7], size: [4.0, 0.3], frame: 0.1, proud: 0.08 });
  kit.lightStrip(cfront, { at: [0, 0.06], length: 4.8, thick: 0.1, proud: 0.05 });

  // ---- Gas main: up from the valve house's roof and over to the arm, resting on its post.
  kit.pipeRun('GasMain', [[0, 4.6, 2.65], [0, 8.0, 2.65], [0, 8.0, -5.6]], { radius: 0.5, bend: 0.9, collars: 2.0, segments: 12, role: 'pipe_metal' });
  kit.mass('MainPost', { x0: -0.5, x1: 0.5, z0: -1.2, z1: -0.2, y0: -0.4, y1: 7.42 }, { floor: 0, plinth: foot });
  kit.mass('MainCradle', { x0: -0.8, x1: 0.8, z0: -1.4, z1: 0, y0: 7.38, y1: 7.55 }, { role: 'infra_metal', floor: 7.38 });

  kit.report();
  return root;
}
