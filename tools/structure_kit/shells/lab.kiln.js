// Station shell (M32.7, #2324): the research lab, one storey, its front room reaching out over the drop on a
// haunched, ribbed underside (a cantilever) or standing on the ground. From the kit's lab trial (`shell_lab.kiln.js`).
// See `habitat.kiln.js` for what every shell program keeps to.
const meta = { name: 'Lab shell (station)' };

const S = defineParams({
  width: { type: 'range', default: 19, min: 15, max: 23, step: 1, unit: 'm' },
  depth: { type: 'range', default: 11, min: 9, max: 13, step: 1, unit: 'm' },
  height: { type: 'range', default: 5.5, min: 4.5, max: 7, step: 0.5, unit: 'm' },
  over: { type: 'range', default: 4, min: 0, max: 6, step: 0.5, unit: 'm', describe: 'How much of the depth reaches out over the drop; 0 stands it all on the ground' },
  rib_pitch: { type: 'range', default: 3.6, min: 2.4, max: 5.5, step: 0.2, unit: 'm' },
  overhang: { type: 'range', default: 1.4, min: 0.6, max: 2.4, step: 0.2, unit: 'm' },
  soffit: { type: 'choice', default: 'corbels', options: ['corbels', 'ribs'] },
  slots: { type: 'choice', default: 'ribbon', options: ['ribbon', 'bays'] },
  mast: { type: 'toggle', default: true },
});

// @structure-kit

async function build() {
  const root = createRoot('LabShell');
  const kit = structureKit(root);
  const hw = S.width / 2, hd = S.depth / 2, zb = -hd + S.over;   // zb: where the ground ends under it

  // The back, on the ground; the front room, if any, a tier reaching from its front wall over the drop.
  const hall = kit.mass('Lab', { x0: -hw, x1: hw, z0: zb, z1: hd, y0: -1.0, y1: S.height },
    { corner: 0.2, floor: 0, plinth: { out: 0.7, height: 0.45 } });
  const pil = { pitch: S.rib_pitch, width: 0.9, depth: 0.45, to: -0.8, foot: { flare: 0.28, height: 0.8 } };
  let front = kit.face(hall, 'south');
  if (S.over > 0) {
    const haunch = Math.min(1.2, S.over * 0.3);
    const tier = kit.cantilever(front, { reach: S.over, from: haunch, to: S.height, haunch, pitch: S.rib_pitch / 2 });
    front = kit.face(tier, 'south');
  }
  kit.envelope({ name: 'Lab', floor: 0, box: { x0: -hw, x1: hw, z0: -hd, z1: hd, y0: 0, y1: S.height } }, { levels: 1 });

  // Front: the science lab's windows over the drop, and a light strip under them.
  if (S.slots === 'ribbon') {
    const n = Math.max(1, Math.floor((front.width - 2) / 4));
    for (let i = 0; i < n; i++) kit.opening(front, { id: `slot${i}`, kind: 'window', at: [(i - (n - 1) / 2) * 4, front.height * 0.45], size: [2.8, 0.5], frame: 0.1 });
  } else {
    kit.bays(front, pil).forEach((b, i) => kit.opening(front, { id: `slot${i}`, kind: 'window', at: [b.u, front.height * 0.45], size: [Math.min(2.2, b.width - 0.6), 0.9], frame: 0.12 }));
  }
  kit.lightStrip(front, { at: [0, 0.3], length: front.width - 1.2, dash: { on: 1.6, gap: 0.5 } });
  if (S.over === 0) kit.ribs(front, pil);

  // Sides and back: a tunnel port mid-wall on each (on the ground's part of the side walls), a gland, a ladder.
  for (const side of ['east', 'west']) {
    const f = kit.face(hall, side);
    kit.tunnelPort(f, { id: side, at: [0, 0.3], live: false });
    if (side === 'west') kit.ladder(f, { id: 'roof', at: [f.width / 2 - 1.2, 0.2] });
    kit.ribs(f, pil);
  }
  const back = kit.face(hall, 'north'), bb = kit.bays(back, pil);
  kit.tunnelPort(back, { id: 'north', at: [0, 0.3], live: false });
  kit.gland(back, { id: 'feed', at: [bb[0].u, 1.0], gauge: 'trunk' });
  kit.ribs(back, pil);

  const roof = kit.roofSlab(hall, { overhang: S.overhang, thickness: 0.6, soffit: S.soffit, pitch: 1.3 });
  if (S.mast) kit.latticeMast('Mast', [hw - 2.2, roof.box.y1, hd - 2.2], { height: 8, base: 1.3, top: 0.45, bays: 6 });

  kit.report();
  root.userData.station = { kind: 'lab', support: S.over > 0 ? 'cantilever' : 'ground', overhang: S.over,
    footprint: { x0: -hw, x1: hw, z0: -hd, z1: hd }, levels: 1, site_tags: S.over > 0 ? ['edge'] : ['flat', 'sheltered'] };
  return root;
}
