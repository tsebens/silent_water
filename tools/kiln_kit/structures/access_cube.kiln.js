// The access cube without its slab (#2403; program assets/models/facilities/access_cube/program.yaml, concept
// `junction_stacked`): the dry cube, 4 x 3 x 3 m of ribbed concrete, the diver's lock on its east side (1.5 x 2 x
// 2.5 m, an opening for its hatch facing east) and a seat on its roof for the docking collar. It stands on whatever is under it: a junction vault's roof, or its own slab
// (`access_cube_slab`, which is built from this one). The cube's floor is at y = `lift` (0 here).
// Not built here, because the game's scene places them: the lock's hatch (panels/capsule_wall_hatch), the docking
// collar (facility_parts/docking_collar) and the interior.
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
  // Four portal ribs, front wall to back wall over the roof; the dock's seat sits between them. Three ribs on the west end.
  kit.ribsAround(cube, { across: 'z', at: [-1.5, -0.5, 0.5, 1.5], w: 0.2, proud: 0.1, y0: Y });
  kit.ribs(west, { name: 'EndRib', at: [-0.9, 0, 0.9], w: 0.2, proud: 0.1, y: yy(0, 2.9) });
  // A kick course round the foot and a cast seam at mid height, between the ribs.
  for (const [F, n] of [[south, 'S'], [north, 'N']]) {
    F.slab(`Kick${n}`, [-1.9, 2], yy(0, 0.3), [0, 0.04], 'concrete_dark');
    F.slab(`Seam${n}`, [-1.9, 2], yy(1.55, 1.57), [0, 0.012], 'concrete_dark');
  }
  west.slab('KickW', [-1.4, 1.4], yy(0, 0.3), [0, 0.04], 'concrete_dark');
  west.slab('SeamW', [-1.4, 1.4], yy(1.55, 1.57), [0, 0.012], 'concrete_dark');

  // The diver's lock: a lower block on the east side with two ribs over its roof. It is hollow behind its outer wall
  // (a pocket 1.6 m wide, 2.2 m high and 1.0 m deep), so the hatch's leaf can swing in. The outer wall has a capsule
  // opening where the game places the capsule wall hatch scaled to a suited diver (1.0 x 2.0 m clear, its collar
  // 1.27 x 2.27 m): 1.1 x 2.1 m, so the collar covers its edge. Grab rungs up the lock's front, a hazard plate each
  // side of the hatch.
  const HATCH_Y = 1.2, NICHE_W = 1.1, NICHE_H = 2.1, LOCK_X = 3.5, POCKET_X = 2.35, WALL_T = 0.15;
  const lock = kit.mass('Lock', { x: [2, POCKET_X], y: yy(0, 2.4), z: [-1, 1] });
  kit.block('LockFloor', [POCKET_X, LOCK_X - WALL_T], yy(0, 0.1), [-1, 1], 'concrete');
  kit.block('LockRoof', [POCKET_X, LOCK_X - WALL_T], yy(2.3, 2.4), [-1, 1], 'concrete');
  kit.block('LockWallS', [POCKET_X, LOCK_X - WALL_T], yy(0.1, 2.3), [-1, -0.8], 'concrete');
  kit.block('LockWallN', [POCKET_X, LOCK_X - WALL_T], yy(0.1, 2.3), [0.8, 1], 'concrete');
  // The outer wall round the opening, in two pours that meet at the hatch's mid height.
  const r = NICHE_W / 2, straight = NICHE_H / 2 - r, hy = Y + HATCH_Y;
  const arc = (cy, from, to) => Array.from({ length: 13 }, (_, i) => {
    const t = (from + (to - from) * i / 12) * Math.PI / 180;
    return [r * Math.cos(t), cy + r * Math.sin(t)];
  });
  const foot = [[-1, Y], [1, Y], [1, hy], [r, hy], ...arc(hy - straight, 0, -180), [-r, hy], [-1, hy]];
  const head = [[1, Y + 2.4], [-1, Y + 2.4], [-1, hy], [-r, hy], ...arc(hy + straight, 180, 0), [r, hy], [1, hy]];
  kit.part('LockFrontFoot', kit.prismGeo(foot, 'x', LOCK_X - WALL_T, LOCK_X), 'concrete');
  kit.part('LockFrontHead', kit.prismGeo(head, 'x', LOCK_X - WALL_T, LOCK_X), 'concrete');
  const whole = { x: [2, LOCK_X], y: yy(0, 2.4), z: [-1, 1], chamfer: null, parent: root };
  const lockEast = kit.face(whole, 'east'), lockSouth = kit.face(whole, 'south'), lockNorth = kit.face(whole, 'north');
  [2.4, 2.9].forEach((x, i) => kit.block(`LockRoofRib_${i}`, [x - 0.1, x + 0.1], yy(2.4, 2.5), [-1, 1], 'concrete_dark'));
  kit.socket('diver_lock', 'capsule_wall_hatch', lockEast.at(0, Y + HATCH_Y, 0), lockEast.normal, [1.0, 2.0]);
  kit.hazard(lockEast, { name: 'HazardN', u: [0.74, 0.97], y: yy(0.05, 0.45) });
  kit.hazard(lockEast, { name: 'HazardS', u: [-0.97, -0.74], y: yy(0.05, 0.45) });
  [0.55, 0.95, 1.35, 1.75].forEach((y, i) => {
    lockSouth.slab(`Rung_${i}`, [2.45, 3.0], yy(y, y + 0.05), [0.07, 0.11], 'infra_metal');
    lockSouth.slab(`Rung_${i}_A`, [2.45, 2.5], yy(y, y + 0.05), [0, 0.07], 'infra_metal');
    lockSouth.slab(`Rung_${i}_B`, [2.95, 3.0], yy(y, y + 0.05), [0, 0.07], 'infra_metal');
  });
  lockSouth.slab('LockKickS', [2, LOCK_X], yy(0, 0.3), [0, 0.04], 'concrete_dark');
  lockNorth.slab('LockKickN', [2, LOCK_X], yy(0, 0.3), [0, 0.04], 'concrete_dark');

  // The dock: a concrete seat on the roof, flush with the rib tops, where the game places the docking collar
  // (facility_parts/docking_collar: a 2.2 m flange, its seal face 0.345 m up, a 1.1 m bore) facing up. The dark disc
  // is the shaft's mouth under the collar's bore.
  kit.block('DockSeat', [-1.3, 1.3], yy(2.9, 3.0), [-1.3, 1.3], 'concrete_dark');
  kit.part('ShaftMouth', cylinderGeo(0.55, 0.55, 0.006, 24), 'trim_black').position.set(0, Y + 3.003, 0);
  kit.socket('dock', 'docking_collar', [0, Y + 3.0, 0], [0, 1, 0], [2.2, 2.2]);

  return root;
}
