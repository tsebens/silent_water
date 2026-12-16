// Station shell (M32.7, #2324): the reactor house, set apart from the habitat. Thick shielding walls (the envelope
// keeps 1.5 m clear of the outside), buttress fins all round, a stack or a containment drum on the roof, the power
// line's gland and one tunnel port mid-front. See `habitat.kiln.js` for what every shell keeps to.
const meta = { name: 'Reactor shell (station)' };

const S = defineParams({
  width: { type: 'range', default: 14, min: 13, max: 16, step: 1, unit: 'm' },
  depth: { type: 'range', default: 16, min: 13, max: 21, step: 1, unit: 'm' },
  height: { type: 'range', default: 7, min: 6, max: 9, step: 0.5, unit: 'm' },
  top: { type: 'choice', default: 'stack', options: ['stack', 'drum', 'both'] },
  fin_pitch: { type: 'range', default: 3.4, min: 2.6, max: 4.5, step: 0.2, unit: 'm' },
  fin_depth: { type: 'range', default: 1.8, min: 1.0, max: 2.8, step: 0.2, unit: 'm' },
});

// @structure-kit

async function build() {
  const root = createRoot('ReactorShell');
  const kit = structureKit(root);
  const hw = S.width / 2, hd = S.depth / 2;

  const house = kit.mass('Reactor', { x0: -hw, x1: hw, z0: -hd, z1: hd, y0: -1.0, y1: S.height },
    { corner: 0.4, chamfer: 0.3, floor: 0, plinth: { out: 1.0, height: 0.7, steps: 2 } });
  kit.envelope(house, { levels: 1, wall: 1.5, slab: 0.5 });
  const fin = { pitch: S.fin_pitch, width: 0.8, depth: S.fin_depth, to: -0.3, slope: 1.2, foot: { flare: 0.5, height: 1.2 } };

  const front = kit.face(house, 'south');
  kit.tunnelPort(front, { id: 'south', at: [0, 0.3], live: false });
  kit.lightStrip(front, { at: [0, S.height - 0.6], length: S.width - 1.6, role: 'infra_lamp_red' });
  kit.ribs(front, fin);
  for (const side of ['east', 'west', 'north']) {
    const f = kit.face(house, side);
    if (side === 'east') kit.gland(f, { id: 'power', at: [0, 1.2], gauge: 'hub' });
    if (side === 'north') kit.grille(f, { id: 'outfall', at: [0, 1.0], size: [2.4, 1.2] });
    kit.ribs(f, fin);
  }

  const roof = kit.roofSlab(house, { overhang: 0.8, thickness: 0.8, soffit: 'ribs', pitch: 1.6 });
  const y = roof.box.y1;
  if (S.top !== 'drum') {
    const stack = kit.drum('Stack', { x: hw - 3, z: hd - 3, r: 1.6 }, { profile: [[1.6, y], [1.6, y + 1.2], [1.2, y + 1.6], [1.0, y + 9]] });
    kit.band(stack, { at: 7.5 });
  }
  if (S.top !== 'stack') {
    const r = Math.min(hw, hd) - 2.5;
    const drum = kit.drum('Containment', { x: -1, z: -0.5, r }, { profile: [[r, y], [r, y + 1.6], [r - 1.1, y + 2.6], [0, y + 2.9]] });
    kit.ribsAround(drum, { count: 12, width: 0.4, depth: 0.5, to: 1.6 });
  }

  kit.report();
  root.userData.station = { kind: 'reactor', support: 'ground', footprint: { x0: -hw, x1: hw, z0: -hd, z1: hd }, levels: 1,
    site_tags: ['flat', 'sheltered'] };
  return root;
}
