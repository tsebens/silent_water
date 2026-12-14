// The deterrent pylon (#2428), from the site's program (assets/models/facilities/deterrent_pylon/program.yaml) and
// its concept (assets/models/concepts/infrastructure/deterrent_pylon/concept/): a heavy square plinth, a ribbed
// 12 m column with cut corners, three buttress fins (north, west, east; the front, toward -z, is clear), a steel
// collar for the lamp ring, the emitter drum with two rows of transducers, the receiver mast, and two service
// hatches with lamp bars on the south face at a diver's working height.
// In the game's site frame (x east, y up, the front toward -z). The sixteen lamps on the collar are the site
// scene's: each is its own node, so a behaviour can put them out one by one.
const meta = { name: 'Deterrent pylon tower' };

// @structure-kit

async function build() {
  const root = createRoot('DeterrentPylonTower');
  const kit = structureKit(root);
  const DECK = 1.5, TOP = 13.5;

  // ---- Plinth: 9 m square, 1.5 m proud, with a broad chamfer.
  kit.mass('Plinth', { x0: -4.5, x1: 4.5, z0: -4.5, z1: 4.5, y0: -0.4, y1: DECK }, { chamfer: 0.3, role: 'concrete_dark', floor: 0 });

  // ---- Column: 3.2 m square with cut corners, 12 m tall, thin ribs up each face.
  const column = kit.mass('Column', { x0: -1.6, x1: 1.6, z0: -1.6, z1: 1.6, y0: DECK - 0.1, y1: TOP }, { corner: 0.3, floor: DECK });
  const rib = { width: 0.1, depth: 0.1, to: 11.8, role: 'concrete_dark' };
  const front = kit.face(column, 'south');
  // The two hatches (on the south wall u = -x): the cell bay to the west, the arming panel to the east.
  kit.opening(front, { kind: 'hatch', id: 'cell_bay', at: [0.7, 0.89], size: [0.62, 0.42], frame: 0.14, proud: 0.15, lamp: true });
  kit.opening(front, { kind: 'hatch', id: 'arm_panel', at: [-0.7, 0.89], size: [0.62, 0.42], frame: 0.14, proud: 0.15, lamp: true });
  kit.ribs(front, { ...rib, at: [-1.25, 0, 1.25], margin: 0.03 });
  for (const side of ['north', 'east', 'west']) kit.ribs(kit.face(column, side), { ...rib, at: [-1.0, 1.0] });

  // ---- Buttress fins on the plinth, 6 m tall, against the other three faces.
  const fin = { y0: DECK - 0.1, y1: 7.5 }, finOpts = { chamfer: 0.25, floor: DECK };
  kit.mass('ButtressN', { x0: -0.5, x1: 0.5, z0: 1.5, z1: 4.5, ...fin }, finOpts);
  kit.mass('ButtressW', { x0: -4.5, x1: -1.5, z0: -0.5, z1: 0.5, ...fin }, finOpts);
  kit.mass('ButtressE', { x0: 1.5, x1: 4.5, z0: -0.5, z1: 0.5, ...fin }, finOpts);

  // ---- The lamp ring's collar: steel, round the column at 11 m. The lamps mount on it.
  kit.drum('Collar', { x: 0, z: 0, r: 2.4, y0: 11.0, y1: 11.5 }, { chamfer: 0.1, role: 'infra_metal', floor: 11.0 });
  kit.anchor('lamp_ring', 'lamp_ring', [0, 11.25, 0], { on: 'Collar' });

  // ---- Emitter: a steel drum on the column's head, two staggered rows of twelve transducers.
  const emitter = kit.drum('Emitter', { x: 0, z: 0, r: 2.2, y0: TOP, y1: 15.5 }, { chamfer: 0.2, role: 'infra_metal', segments: 24, floor: TOP });
  kit.lampBand(emitter, { at: 0.6, count: 12, height: 0.46, fill: 0.42, role: 'trim_black', collar: false });
  kit.lampBand(emitter, { at: 1.4, count: 12, height: 0.46, fill: 0.42, start: 15, role: 'trim_black', collar: false });
  kit.anchor('emitter', 'emitter', [0, 14.5, 0], { on: 'Emitter' });

  // ---- Receiver mast on the emitter's top.
  kit.drum('Mast', { x: 0, z: 0, r: 0.25, y0: 15.45, y1: 18.0 }, { role: 'infra_metal_light', segments: 8, floor: 15.5 });

  kit.report();
  return root;
}
