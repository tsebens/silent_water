// kit:extends access_cube
// The access cube on its slab (#2403): `access_cube` lifted 0.5 m onto the program's plinth (6.5 x 4.2 x 0.5 m), for
// standing on the seabed. The slab reaches 0.4 m past the lock's door as its step. Everything above the slab is the
// base model's; change it there.
const meta = { name: 'Access cube on its slab', role: 'building' };
const SLAB_H = 0.5;

function build() {
  const root = build_access_cube({ lift: SLAB_H });
  const kit = structureKit(root);
  const slab = kit.mass('Slab', { x: [-2.6, 3.9], y: [0, SLAB_H], z: [-2.1, 2.1] }, { chamfer: { across: 'x', size: 0.1 } });
  // A dark band round the slab's foot, and a hazard edge on the step in front of the lock's door.
  for (const side of ['south', 'north', 'east', 'west']) {
    const F = kit.face(slab, side);
    F.slab(`SlabFoot_${side}`, F.u, [0, 0.14], [0, 0.04], 'concrete_dark');
  }
  kit.hazard(kit.face(slab, 'east'), { name: 'StepHazard', u: [-0.7, 0.7], y: [0.2, 0.38] });
  return root;
}
