// Station shell (M32.7, #2324): the compact station, the siting ladder's last rung: the whole station in one block.
// Quarters, galley and airlock along the front, the docking collar under a short arm at the front's middle, the
// workshop and life support behind, one tunnel port at the back (for an optional reactor). See `habitat.kiln.js`.
const meta = { name: 'Compact station shell (station)' };

const S = defineParams({
  width: { type: 'range', default: 23, min: 18, max: 25, step: 1, unit: 'm' },
  depth: { type: 'range', default: 15, min: 12, max: 17, step: 1, unit: 'm' },
  height: { type: 'range', default: 5, min: 4.5, max: 6.5, step: 0.5, unit: 'm' },
  rib_pitch: { type: 'range', default: 3.6, min: 2.6, max: 5, step: 0.2, unit: 'm' },
  stub: { type: 'range', default: 4, min: 3, max: 6, step: 0.5, unit: 'm', describe: 'How far the collar\'s arm reaches out of the front' },
  mast: { type: 'toggle', default: true },
});

// @structure-kit

async function build() {
  const root = createRoot('CompactShell');
  const kit = structureKit(root);
  const hw = S.width / 2, hd = S.depth / 2;

  const block = kit.mass('Compact', { x0: -hw, x1: hw, z0: -hd, z1: hd, y0: -1.0, y1: S.height },
    { corner: 0.2, floor: 0, plinth: { out: 0.7, height: 0.45 } });
  kit.envelope(block, { levels: 1 });
  const pil = { pitch: S.rib_pitch, width: 0.9, depth: 0.45, to: -0.8, foot: { flare: 0.28, height: 0.8 } };

  // Front: slots either side of the collar's arm; the arm reaches out at floor level with the collar under its end.
  const front = kit.face(block, 'south');
  const arm = kit.cantilever(front, { reach: S.stub, from: 0.6, to: 3.2, at: 0, width: 5, haunch: 0.6, soffit: 'none' });
  kit.lightStrip(kit.face(arm, 'south'), { at: [0, 0.2], length: 4.2 });
  kit.anchor('collar', 'dock', [0, 0, -hd - S.stub + 2.2], { on: 'Compact' });
  kit.bays(front, pil).forEach((b, i) => {
    if (Math.abs(b.u) < 3.4) return;
    kit.opening(front, { id: `slot${i}`, kind: 'window', at: [b.u, S.height * 0.5], size: [Math.min(2.2, b.width - 0.6), 0.45], frame: 0.1 });
  });
  kit.ribs(front, pil);

  for (const side of ['east', 'west']) kit.ribs(kit.face(block, side), pil);
  const back = kit.face(block, 'north'), bb = kit.bays(back, pil);
  kit.tunnelPort(back, { id: 'north', at: [0, 0.3], live: false });
  kit.gland(back, { id: 'power', at: [bb[0].u, 1.0], gauge: 'trunk' });
  kit.ribs(back, pil);

  const roof = kit.roofSlab(block, { overhang: 1.0, thickness: 0.6, soffit: 'corbels', pitch: 1.3 });
  if (S.mast) kit.latticeMast('Mast', [hw - 2.2, roof.box.y1, hd - 2.2], { height: 8, base: 1.3, top: 0.45, bays: 6 });

  kit.report();
  root.userData.station = { kind: 'compact', support: 'ground', footprint: { x0: -hw, x1: hw, z0: -hd, z1: hd }, levels: 1,
    site_tags: ['flat', 'edge'] };
  return root;
}
