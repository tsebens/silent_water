// The automated lab's plinth (#2429), from the site's program (assets/models/facilities/automated_lab/program.yaml):
// a stepped slab 3.8 x 3.0 m and 0.3 m proud, its upper step 0.1 m in from the lower one's edge. The armoured pod, the
// masts and the cables that stand on it are the site scene's.
// In the game's site frame (x east, y up, the front toward -z).
const meta = { name: 'Automated lab plinth' };

// @structure-kit

async function build() {
  const root = createRoot('AutomatedLabPlinth');
  const kit = structureKit(root);
  kit.mass('Step', { x0: -1.9, x1: 1.9, z0: -1.5, z1: 1.5, y0: -0.4, y1: 0.15 }, { chamfer: 0.03, floor: 0 });
  kit.mass('Top', { x0: -1.8, x1: 1.8, z0: -1.4, z1: 1.4, y0: 0.1, y1: 0.3 }, { chamfer: 0.03, floor: 0.15 });
  kit.report();
  return root;
}
