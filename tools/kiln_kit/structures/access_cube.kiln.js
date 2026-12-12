// The access cube without its slab (#2403; program assets/models/facilities/access_cube/program.yaml, concept
// `junction_stacked`): the dry cube, 4 x 3 x 3 m of ribbed concrete, the diver's lock on its east side (1.5 x 2 x
// 2.5 m, the outer door facing east) and the steel docking saddle on its roof (3.2 x 2.4 x 0.35 m) with the connector
// ring round the roof hatch. It stands on whatever is under it: a junction vault's roof, or its own slab
// (`access_cube_slab`, which is built from this one). The cube's floor is at y = `lift` (0 here).
// Not built here, because the game's scene places them: the lock's door leaf, the roof hatch's leaf and the interior.
// Built with the structure kit (tools/kiln_kit/kit.js), which build.py puts in front of this.
const meta = { name: 'Access cube', role: 'building' };

function build(opts = {}) {
  const root = createRoot('AccessCube');
  const kit = structureKit(root);
  const Y = opts.lift || 0;
  const yy = (a, b) => [Y + a, Y + b];

  // The cube. Its body stands 0.1 m inside the 4 x 3 x 3 m envelope on the ribbed sides; the ribs fill it out.
  const cube = kit.mass('Cube', { x: [-1.9, 2], y: yy(0, 2.9), z: [-1.4, 1.4] });
  const south = kit.face(cube, 'south'), north = kit.face(cube, 'north'), west = kit.face(cube, 'west');
  // Four portal ribs, front wall to back wall over the roof; the saddle rests on them. Three ribs on the west end.
  kit.ribsAround(cube, { across: 'z', at: [-1.5, -0.5, 0.5, 1.5], w: 0.2, proud: 0.1, y0: Y });
  kit.ribs(west, { name: 'EndRib', at: [-0.9, 0, 0.9], w: 0.2, proud: 0.1, y: yy(0, 2.9) });
  // A kick course round the foot and a cast seam at mid height, between the ribs.
  for (const [F, n] of [[south, 'S'], [north, 'N']]) {
    F.slab(`Kick${n}`, [-1.9, 2], yy(0, 0.3), [0, 0.04], 'concrete_dark');
    F.slab(`Seam${n}`, [-1.9, 2], yy(1.55, 1.57), [0, 0.012], 'concrete_dark');
  }
  west.slab('KickW', [-1.4, 1.4], yy(0, 0.3), [0, 0.04], 'concrete_dark');
  west.slab('SeamW', [-1.4, 1.4], yy(1.55, 1.57), [0, 0.012], 'concrete_dark');

  // The diver's lock: a lower block on the east side, two ribs over its roof, the outer door in a steel frame under
  // a hood with a lamp bar, grab rungs up its front and a hazard plate each side of the door.
  const lock = kit.mass('Lock', { x: [2, 3.45], y: yy(0, 2.4), z: [-1, 1] });
  const lockEast = kit.face(lock, 'east'), lockSouth = kit.face(lock, 'south'), lockNorth = kit.face(lock, 'north');
  [2.4, 2.9].forEach((x, i) => kit.block(`LockRoofRib_${i}`, [x - 0.1, x + 0.1], yy(2.4, 2.5), [-1, 1], 'concrete_dark'));
  const door = kit.opening(lockEast, { name: 'diver_lock', kind: 'lock_door', u: 0, y: Y + 1.23, w: 1.1, h: 2.06,
    frame: 0.15, proud: 0.05, hood: { proud: 0.25, h: 0.12 }, role: 'infra_metal' });
  kit.lightStrip(lockEast, { name: 'LockLamp', u: 0, y: door.y[1] - 0.06, w: 0.8, h: 0.05, out: [door.hood.proud, door.hood.proud + 0.02] });
  kit.hazard(lockEast, { name: 'HazardN', u: [0.76, 0.98], y: yy(0.2, 0.85) });
  kit.hazard(lockEast, { name: 'HazardS', u: [-0.98, -0.76], y: yy(0.2, 0.85) });
  [0.55, 0.95, 1.35, 1.75].forEach((y, i) => {
    lockSouth.slab(`Rung_${i}`, [2.45, 3.0], yy(y, y + 0.05), [0.07, 0.11], 'infra_metal');
    lockSouth.slab(`Rung_${i}_A`, [2.45, 2.5], yy(y, y + 0.05), [0, 0.07], 'infra_metal');
    lockSouth.slab(`Rung_${i}_B`, [2.95, 3.0], yy(y, y + 0.05), [0, 0.07], 'infra_metal');
  });
  lockSouth.slab('LockKickS', [2, 3.45], yy(0, 0.3), [0, 0.04], 'concrete_dark');
  lockNorth.slab('LockKickN', [2, 3.45], yy(0, 0.3), [0, 0.04], 'concrete_dark');

  // The docking saddle: a steel slab on the roof ribs with chamfered ends, two keel rails along the sub's length,
  // and the connector ring round the roof hatch at its centre. Its top (3.35 m) is where the sub's keel rests.
  kit.mass('Saddle', { x: [-1.6, 1.6], y: yy(2.99, 3.3), z: [-1.2, 1.2] }, { chamfer: { across: 'x', size: 0.12 }, role: 'infra_metal' });
  for (const [z, n] of [[-0.95, 'S'], [0.95, 'N']])
    kit.block(`SaddleRail${n}`, [-1.4, 1.4], yy(3.3, 3.35), [z - 0.09, z + 0.09], 'infra_metal_light');
  kit.part('ConnectorRing', cylinderGeo(0.64, 0.64, 0.05, 24), 'infra_metal_light').position.set(0, Y + 3.325, 0);
  kit.part('RoofHatchWell', cylinderGeo(0.5, 0.5, 0.054, 24), 'trim_black').position.set(0, Y + 3.325, 0);
  kit.socket('roof_hatch', 'roof_hatch', [0, Y + 3.3, 0], [0, 1, 0], [1.0, 1.0]);
  kit.socket('dock_saddle', 'dock', [0, Y + 3.35, 0], [0, 1, 0], [3.2, 2.4]);

  return root;
}
