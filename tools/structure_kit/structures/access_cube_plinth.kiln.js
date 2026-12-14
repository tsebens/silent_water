// The access cube's plinth alone (#2452): the 6.5 x 4.2 x 0.5 m slab a site stands the shared `dry_cube` on, with the
// step in front of the lock's door marked. The same slab as `access_cube_slab` (tools/kiln_kit/structures), without
// the cube, for site scenes that instance the `dry_cube` scene themselves.
// In the cube's frame: x east (the lock on +x), y up from the seabed, the cube's centre at x = z = 0.
const meta = { name: 'Access cube plinth' };

// @structure-kit

async function build() {
  const root = createRoot('AccessCubePlinth');
  const kit = structureKit(root);
  kit.mass('Slab', { x0: -2.6, x1: 3.9, z0: -2.1, z1: 2.1, y0: -0.4, y1: 0.5 }, { chamfer: 0.1, floor: 0 });
  // A hazard plate on the step's edge, in front of the lock's door.
  kit.mass('StepHazard', { x0: 3.8, x1: 3.93, z0: -0.7, z1: 0.7, y0: 0.2, y1: 0.38 }, { role: 'hazard_stripe', floor: 0.2 });
  kit.report();
  return root;
}
