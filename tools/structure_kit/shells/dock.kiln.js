// Station shell (M32.7, #2324): the docking arm. Its back stands on the ledge; its front reaches out over the drop,
// with the docking collar in its floor (the sub rises from below and mates its dorsal hatch to it, #842), a keel beam
// either side of the collar and a lit soffit. The tunnel port is mid-wall at the back. Struts down the cliff depend on
// the site, so assembly adds them. See `habitat.kiln.js` for what every shell keeps to.
const meta = { name: 'Docking arm shell (station)' };

const S = defineParams({
  width: { type: 'range', default: 8, min: 7, max: 9, step: 1, unit: 'm' },
  depth: { type: 'range', default: 13, min: 9, max: 15, step: 1, unit: 'm' },
  height: { type: 'range', default: 4, min: 3.5, max: 5, step: 0.5, unit: 'm' },
  over: { type: 'range', default: 8, min: 0, max: 10, step: 0.5, unit: 'm', describe: 'How much of the arm reaches out over the drop; 0 for a pier on the ground' },
  keel: { type: 'range', default: 2.0, min: 1.0, max: 3.0, step: 0.5, unit: 'm' },
  hood: { type: 'toggle', default: true, describe: 'A hood over the arm\'s front with a lamp band' },
});

// @structure-kit

async function build() {
  const root = createRoot('DockShell');
  const kit = structureKit(root);
  const hw = S.width / 2, hd = S.depth / 2, zb = -hd + S.over, collar = -hd + 3.0;

  const arm = kit.mass('Dock', { x0: -hw, x1: hw, z0: -hd, z1: hd, y0: S.over > 0 ? -0.8 : -1.0, y1: S.height },
    { corner: 0.2, chamfer: 0.15, floor: 0, plinth: S.over > 0 ? null : { out: 0.6, height: 0.4 } });
  kit.envelope(arm, { levels: 1 });

  // Under the overhang: a keel beam either side of the collar's trunk, the trunk itself, and a lamp band round it.
  if (S.over > 0) {
    for (const x of [-hw + 0.6, hw - 0.6]) {
      kit.mass(`Keel${x < 0 ? 'W' : 'E'}`, { x0: x - 0.45, x1: x + 0.45, z0: -hd + 0.4, z1: Math.min(zb + 1.5, hd - 0.5), y0: -0.8 - S.keel, y1: -0.8 },
        { chamfer: 0.12 });
    }
    const trunk = kit.drum('Trunk', { x: 0, z: collar, r: 1.6, y0: -2.2, y1: -0.8 });
    kit.lampBand(trunk, { at: 0.3, count: 8 });
  }
  kit.anchor('collar', 'dock', [0, S.over > 0 ? -2.2 : 0, collar], { on: 'Dock' });

  // Front: the arm's end over the chasm, blank but for a slot and the hood's lamp band.
  const front = kit.face(arm, 'south');
  kit.opening(front, { id: 'slot', kind: 'window', at: [0, S.height * 0.5], size: [Math.min(3.2, S.width - 2), 0.45], frame: 0.1 });
  kit.lightStrip(front, { at: [0, 0.25], length: S.width - 1.0 });
  if (S.hood) {
    const h = kit.cantilever(front, { reach: 1.2, from: S.height - 0.9, to: S.height, haunch: 0.3, soffit: 'none' });
    kit.lightStrip(kit.face(h, 'south'), { at: [0, 0.1], length: S.width - 0.8, role: 'infra_lamp_amber' });
  }

  // Sides: light strips along the arm; back: the tunnel port mid-wall.
  for (const side of ['east', 'west']) {
    const f = kit.face(arm, side);
    kit.lightStrip(f, { at: [0, S.height - 0.4], length: f.width - 1.0, dash: { on: 1.4, gap: 0.6 } });
    kit.ribs(f, { pitch: 3.2, width: 0.6, depth: 0.35, to: -0.5 });
  }
  const back = kit.face(arm, 'north');
  kit.tunnelPort(back, { id: 'north', at: [0, 0.3], live: false });

  kit.roofSlab(arm, { overhang: 0.5, thickness: 0.5, soffit: 'none' });
  kit.report();
  root.userData.station = { kind: 'dock', support: S.over > 0 ? 'cantilever' : 'ground', overhang: S.over,
    footprint: { x0: -hw, x1: hw, z0: -hd, z1: hd }, levels: 1, site_tags: S.over > 0 ? ['edge'] : ['flat', 'edge'] };
  return root;
}
