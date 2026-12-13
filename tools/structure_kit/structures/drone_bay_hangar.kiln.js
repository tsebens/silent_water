// The drone bay's hangar (#2426), from the site's program (assets/models/facilities/drone_bay/program.yaml, draft 1)
// and its concept (assets/models/concepts/infrastructure/drone_bay/concept/drone_bay_three_quarter.png): a broad
// plinth, two side walls with three deep fins each, a back wall with the charging spine's plinth in front of it, and
// a deep roof slab over the open front on a grid of soffit beams.
// In the game's site frame (x east, y up, the front toward -z). The front is open: the kit cuts no walls, so the
// hangar is built from separate masses. The cradles, the racked drone and the spine's chargers are the site scene's
// interior; the mast, pinger, work lights, cables and the access cube behind the hangar are the site scene's too.
const meta = { name: 'Drone bay hangar' };

// @structure-kit

async function build() {
  const root = createRoot('DroneBayHangar');
  const kit = structureKit(root);
  const FLOOR = 1.0, EAVE = 5.5;

  // ---- Plinth: 20 x 16 m, 1 m proud.
  kit.mass('Plinth', { x0: -10, x1: 10, z0: -4, z1: 12, y0: -0.4, y1: FLOOR }, { chamfer: 0.12, floor: 0 });

  // ---- Side walls, 1 m thick, with three fins on each outer face (z -2, 2 and 6), their tops sloped.
  const fin = { width: 0.8, depth: 1.0, to: 4.2, slope: 0.5, foot: { flare: 0.12, height: 0.4 }, role: 'concrete' };
  const west = kit.mass('WallW', { x0: -8.5, x1: -7.5, z0: -3, z1: 7.4, y0: FLOOR - 0.1, y1: EAVE }, { role: 'concrete_dark', floor: FLOOR });
  const east = kit.mass('WallE', { x0: 7.5, x1: 8.5, z0: -3, z1: 7.4, y0: FLOOR - 0.1, y1: EAVE }, { role: 'concrete_dark', floor: FLOOR });
  kit.ribs(kit.face(west, 'west'), { ...fin, at: [-4.2, -0.2, 3.8] });
  kit.ribs(kit.face(east, 'east'), { ...fin, at: [-3.8, 0.2, 4.2] });
  // The walls' front ends, where the drones pass: a dark jamb plate each, with an amber strip at eye height.
  for (const wall of [west, east]) {
    kit.lightStrip(kit.face(wall, 'south'), { at: [0, 2.2], length: 1.6, upright: true, thick: 0.12, proud: 0.04 });
  }

  // ---- Back: the wall, and the charging spine's plinth standing in front of it.
  const back = kit.mass('Back', { x0: -8.5, x1: 8.5, z0: 7.4, z1: 8, y0: FLOOR - 0.1, y1: EAVE }, { role: 'concrete_dark', floor: FLOOR });
  kit.ribs(kit.face(back, 'north'), { width: 0.6, depth: 0.35, at: [-6, -2, 2, 6], to: 4.3, foot: { flare: 0.1, height: 0.4 } });
  kit.mass('Spine', { x0: -7.5, x1: 7.5, z0: 6.5, z1: 7.45, y0: FLOOR - 0.1, y1: 4.0 }, { chamfer: 0.08, role: 'concrete_dark', floor: FLOOR });

  // ---- Roof slab: 19 x 11.5 m and 1.2 m deep, half a metre out over the open front.
  const roof = kit.mass('Roof', { x0: -9.5, x1: 9.5, z0: -3.5, z1: 8, y0: EAVE, y1: 6.7 }, { chamfer: 0.15, floor: EAVE });
  kit.lightStrip(kit.face(roof, 'south'), { at: [0, 0.3], length: 14, dash: { on: 1.2, gap: 0.6 }, thick: 0.1, proud: 0.04 });
  // Soffit beams: two across and four along, none on the centre line.
  for (const [i, z] of [-1.0, 2.5].entries()) {
    kit.mass(`BeamAcross${i + 1}`, { x0: -7.55, x1: 7.55, z0: z - 0.2, z1: z + 0.2, y0: EAVE - 0.3, y1: EAVE + 0.05 }, { floor: EAVE - 0.3 });
  }
  for (const [i, x] of [-5.2, -2.6, 2.6, 5.2].entries()) {
    kit.mass(`BeamAlong${i + 1}`, { x0: x - 0.2, x1: x + 0.2, z0: -3.5, z1: 6.55, y0: EAVE - 0.3, y1: EAVE + 0.05 }, { floor: EAVE - 0.3 });
  }

  // ---- Where the beacon mast and the homing pinger stand, on the roof.
  kit.anchor('mast', 'mast', [7.5, roof.box.y1, 7], { on: 'Roof' });
  kit.anchor('pinger', 'pinger', [-7.5, roof.box.y1, -2.5], { on: 'Roof' });

  kit.report();
  return root;
}
