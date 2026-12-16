// Station shell (M32.7, #2324): a habitat, two storeys of living and work for the research station's crew. One
// parametric program; a sweep of its numbers makes the shells Tristan chooses from (README, "Station shells").
//
// The shell stops at its floor: stilts, struts and the slab under it depend on the site, so assembly builds them
// (M32.8). The footprint is centred on the origin, on the 0.5 m grid; tunnel ports stand mid-wall on the sides and
// the back, where the habitat templates put their hall and lobby. `root.userData.station` records what the generator
// needs (kind, footprint, support); `shells.py` turns it and the kit's sockets and envelope into a StructureDef.
const meta = { name: 'Habitat shell (station)' };

const S = defineParams({
  width: { type: 'range', default: 22, min: 16, max: 27, step: 1, unit: 'm' },
  depth: { type: 'range', default: 18, min: 15, max: 23, step: 1, unit: 'm' },
  level_h: { type: 'range', default: 3.4, min: 3.0, max: 4.0, step: 0.2, unit: 'm' },
  rib: { type: 'choice', default: 'fins', options: ['fins', 'pilasters'] },
  rib_pitch: { type: 'range', default: 3.6, min: 2.4, max: 5.5, step: 0.2, unit: 'm' },
  band: { type: 'range', default: 1.5, min: 0, max: 2.5, step: 0.5, unit: 'm', describe: 'How far the upper storey\'s band reaches out over the front; 0 for a flush front' },
  slots: { type: 'choice', default: 'ribbon', options: ['ribbon', 'bays', 'sparse'] },
  overhang: { type: 'range', default: 1.2, min: 0.6, max: 2.4, step: 0.2, unit: 'm' },
  soffit: { type: 'choice', default: 'corbels', options: ['corbels', 'ribs'] },
  mast: { type: 'toggle', default: true },
});

// @structure-kit

async function build() {
  const root = createRoot('HabitatShell');
  const kit = structureKit(root);
  const hw = S.width / 2, hd = S.depth / 2, levels = 2, height = levels * S.level_h + 0.4;

  const hall = kit.mass('Habitat', { x0: -hw, x1: hw, z0: -hd, z1: hd, y0: -1.0, y1: height },
    { corner: 0.2, floor: 0, plinth: { out: 0.7, height: 0.45 } });
  kit.envelope(hall, { levels });
  const rib = S.rib === 'fins'
    ? { pitch: S.rib_pitch, width: 0.5, depth: 1.1, to: -0.6, slope: 0.6, foot: { flare: 0.3, height: 0.9 } }
    : { pitch: S.rib_pitch, width: 0.9, depth: 0.45, to: -0.8, foot: { flare: 0.28, height: 0.8 } };

  // Front, toward the drop: the lower storey in shallow pilasters with a slot per bay; the upper storey a tier reaching
  // out over it, with a ribbon of slots and a light strip under its lip.
  const front = kit.face(hall, 'south');
  const pil = { pitch: S.rib_pitch, width: 0.9, depth: 0.45, to: S.band > 0 ? S.level_h - 0.3 : -0.8, foot: { flare: 0.28, height: 0.8 } };
  kit.bays(front, pil).forEach((b, i) => {
    if (S.slots === 'sparse' && i % 2) return;
    const w = S.slots === 'ribbon' ? b.width - 0.6 : Math.min(1.6, b.width - 0.8);
    kit.opening(front, { id: `slot0_${i}`, kind: 'window', at: [b.u, S.level_h * 0.45], size: [w, 0.45], frame: 0.1 });
  });
  const upper = S.band > 0
    ? kit.face(kit.cantilever(front, { reach: S.band, from: S.level_h, to: height, haunch: 0.6, pitch: S.rib_pitch / 2 }), 'south')
    : front;
  const n = Math.max(1, Math.floor((upper.width - 2) / (S.slots === 'sparse' ? 6 : 4)));
  for (let i = 0; i < n; i++) {
    kit.opening(upper, { id: `slot1_${i}`, kind: 'window', at: [(i - (n - 1) / 2) * (upper.width - 2) / n, (S.band > 0 ? 0 : S.level_h) + S.level_h * 0.45],
      size: [S.slots === 'ribbon' ? 2.8 : 1.6, 0.45], frame: 0.1 });
  }
  kit.lightStrip(upper, { at: [0, S.band > 0 ? 0.12 : S.level_h + 0.1], length: upper.width - 1.2, dash: { on: 1.6, gap: 0.5 } });
  kit.ribs(front, pil);

  // Sides: a tunnel port mid-wall on each, and a ladder to the roof on the west.
  for (const side of ['east', 'west']) {
    const f = kit.face(hall, side);
    kit.tunnelPort(f, { id: side, at: [0, 0.3], live: false });
    if (side === 'west') kit.ladder(f, { id: 'roof', at: [f.width / 2 - 1.6, 0.2] });
    kit.ribs(f, rib);
  }

  // Back: the third tunnel port, mid-wall, a cable gland and the readout's place.
  const back = kit.face(hall, 'north'), bb = kit.bays(back, rib);
  kit.tunnelPort(back, { id: 'north', at: [0, 0.3], live: false });
  kit.gland(back, { id: 'feed', at: [bb[0].u, 1.0], gauge: 'trunk' });
  kit.mount(back, { kind: 'readout', id: 'status', at: [bb[bb.length - 1].u, 1.4], size: [0.6, 0.45] });
  kit.ribs(back, rib);

  const roof = kit.roofSlab(hall, { overhang: S.band > 0 ? Math.min(S.overhang, 0.6) : S.overhang, thickness: 0.6, soffit: S.soffit, pitch: 1.3 });
  if (S.mast) kit.latticeMast('Mast', [hw - 2.2, roof.box.y1, hd - 2.2], { height: 9, base: 1.4, top: 0.45, bays: 7 });

  kit.report();
  root.userData.station = { kind: 'habitat', support: 'ground', footprint: { x0: -hw, x1: hw, z0: -hd, z1: hd }, levels,
    level_h: S.level_h, site_tags: ['flat', 'sheltered'] };
  return root;
}
