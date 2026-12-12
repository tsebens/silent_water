// Structure kit demo (#2377): a small block that uses every call in the first batch. Not a game asset.
const meta = { name: 'Structure kit demo block' };

// @structure-kit

async function build() {
  const root = createRoot('DemoBlock');
  const kit = structureKit(root);

  const hall = kit.mass('Hall', { x0: -8, x1: 8, z0: -5, z1: 5, y0: -1.0, y1: 5.6 },
    { corner: 0.25, plinth: { out: 0.9, height: 0.5, steps: 2 } });

  // Front: openings centred in the bays between the pilasters.
  const front = kit.face(hall, 'south');
  const pil = { pitch: 2.8, width: 0.9, depth: 0.45, to: -0.9, foot: { flare: 0.3, height: 0.8 } };
  const bay = kit.bays(front, pil);
  kit.opening(front, { id: 'door', kind: 'door', at: [bay[0].u, 0.5], size: [1.3, 2.1], hood: true, lamp: true, hazard: true });
  kit.opening(front, { id: 'hatch', kind: 'hatch', at: [bay[4].u, 1.1], size: [1.2, 1.2], hood: true, lamp: true, hazard: true });
  for (const i of [1, 2, 3]) kit.opening(front, { id: `slot${i}`, kind: 'window', at: [bay[i].u, 2.7], size: [1.5, 0.4], frame: 0.1 });
  kit.ribs(front, pil);

  const east = kit.face(hall, 'east');
  const ebay = kit.bays(east, pil);
  kit.opening(east, { id: 'panel', kind: 'panel', at: [ebay[1].u, 1.2], size: [1.2, 1.0], lamp: true });
  kit.opening(east, { id: 'spare', kind: 'hatch', at: [ebay[0].u, 1.1], size: [1.0, 1.0], live: false });
  kit.ribs(east, pil);
  kit.ribs(kit.face(hall, 'west'), { count: 9, width: 0.35, depth: 0.7, to: -0.9, slope: 0.5 });
  kit.ribs(kit.face(hall, 'north'), { pitch: 2.8, width: 0.9, depth: 0.45, to: -0.9 });

  const roof = kit.roofSlab(hall, { overhang: 1.4, thickness: 0.7, soffit: { south: 'corbels', north: 'corbels', east: 'ribs', west: 'ribs' }, pitch: 1.3 });
  const eaves = kit.face(roof, 'south');
  kit.lightStrip(eaves, { at: [0, 0.07], length: eaves.width - 1.0, dash: { on: 1.6, gap: 0.5 } });
  kit.lightStrip(front, { at: [bay[4].u + 1.0, 2.0], length: 1.4, upright: true, role: 'infra_lamp_red' });

  // A second mass on the roof, to show that a roof slab is a mass too.
  const core = kit.mass('Core', { x0: -3, x1: 3, z0: -2, z1: 3, y0: 6.3, y1: 9.2 }, { chamfer: 0.35, corner: 0.2 });
  kit.ribs(kit.face(core, 'south'), { count: 5, width: 0.3, depth: 0.25 });
  kit.lightStrip(kit.face(core, 'south'), { at: [0, 2.2], length: 5.0, dash: { on: 0.25, gap: 0.25 }, thick: 0.18 });

  kit.report();
  return root;
}
