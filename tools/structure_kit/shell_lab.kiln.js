// Structure kit (#2377): a parametric lab shell, to try the shell library's idea (#2324): one script, a range of
// numbers, a sheet of shells to choose from. An edge structure: its back stands on the ledge (on a plinth, or on
// stilts when `stilt` is above zero) and its front tier reaches out over the drop. Not a game asset yet.
const meta = { name: 'Lab shell (structure kit)' };

const S = defineParams({
  width: { type: 'range', default: 22, min: 14, max: 34, step: 1, unit: 'm' },
  depth: { type: 'range', default: 12, min: 9, max: 18, step: 1, unit: 'm' },
  height: { type: 'range', default: 6.5, min: 5, max: 10, step: 0.5, unit: 'm' },
  levels: { type: 'int', default: 1, min: 1, max: 2 },
  rib_pitch: { type: 'range', default: 3.6, min: 2.4, max: 5.5, step: 0.2, unit: 'm' },
  overhang: { type: 'range', default: 1.4, min: 0.6, max: 2.4, step: 0.2, unit: 'm' },
  reach: { type: 'range', default: 3.5, min: 0, max: 6, step: 0.5, unit: 'm', describe: 'How far the front tier reaches over the drop; 0 for none' },
  stilt: { type: 'range', default: 0, min: 0, max: 7, step: 0.5, unit: 'm', describe: 'Height of the floor above the ground; 0 stands it on a plinth' },
  soffit: { type: 'choice', default: 'corbels', options: ['corbels', 'ribs'] },
  mast: { type: 'toggle', default: true },
});

// @structure-kit

async function build() {
  const root = createRoot('LabShell');
  const kit = structureKit(root);
  const hw = S.width / 2, hd = S.depth / 2, raised = S.stilt > 0;

  const hall = kit.mass('Lab', { x0: -hw, x1: hw, z0: -hd, z1: hd, y0: raised ? S.stilt : -1.0, y1: (raised ? S.stilt : 0) + S.height },
    { corner: 0.2, floor: raised ? S.stilt : 0, plinth: raised ? null : { out: 0.7, height: 0.45 } });
  if (raised) {
    kit.legs(hall, { count: [Math.max(2, Math.round(S.width / 7) + 1), 2], inset: 1.0, section: [0.9, 0.9], splay: 0.8 });
    kit.foundation(hall, { out: 1.6 });
  }
  kit.envelope(hall, { levels: S.levels });
  const pil = { pitch: S.rib_pitch, width: 0.9, depth: 0.45, to: -0.8, foot: raised ? null : { flare: 0.28, height: 0.8 } };

  // Front, toward the drop: the tier, with a ribbon of window slots and a light strip along its edge.
  const front = kit.face(hall, 'south');
  if (S.reach > 0) {
    const tier = kit.cantilever(front, { reach: S.reach, from: S.height * 0.5, haunch: Math.min(1.0, S.height * 0.15), pitch: S.rib_pitch / 2,
      struts: raised ? 0 : Math.max(2, Math.round(S.width / 7)) });
    const edge = kit.face(tier, 'south'), n = Math.max(1, Math.floor((edge.width - 2) / 4));
    for (let i = 0; i < n; i++) kit.opening(edge, { id: `slot${i + 1}`, kind: 'window', at: [(i - (n - 1) / 2) * 4, edge.height * 0.5 - 0.225], size: [2.5, 0.45], frame: 0.1 });
    kit.lightStrip(edge, { at: [0, 0.12], length: edge.width - 1.2, dash: { on: 1.6, gap: 0.5 } });
  } else {
    const bay = kit.bays(front, pil);
    bay.forEach((b, i) => kit.opening(front, { id: `slot${i + 1}`, kind: 'window', at: [b.u, S.height * 0.55], size: [Math.min(2.5, b.width - 0.6), 0.45], frame: 0.1 }));
  }
  kit.ribs(front, { ...pil, to: S.reach > 0 ? S.height * 0.5 - 1.0 : -0.8 });

  // Sides: a tunnel port each, blank until a tunnel is fitted, and a ladder place on the west.
  for (const side of ['east', 'west']) {
    const f = kit.face(hall, side);
    kit.tunnelPort(f, { id: side, at: [0, raised ? 0.3 : 0.5], live: false });
    if (side === 'west') kit.ladder(f, { id: 'roof', at: [f.width / 2 - 1.6, 0.2] });
    kit.ribs(f, pil);
  }

  // Back, on the ledge: the door, a cable gland and the readout's place.
  const back = kit.face(hall, 'north'), bbay = kit.bays(back, pil), mid = Math.floor(bbay.length / 2);
  kit.opening(back, { id: 'door', kind: 'door', at: [bbay[mid].u, raised ? 0.15 : 0.5], size: [1.3, 2.1], hood: true, lamp: true, hazard: true });
  kit.gland(back, { id: 'feed', at: [bbay[0].u, 1.0], gauge: 'trunk' });
  kit.mount(back, { kind: 'readout', id: 'status', at: [bbay[bbay.length - 1].u, 1.4], size: [0.6, 0.45] });
  kit.ribs(back, pil);

  const roof = kit.roofSlab(hall, { overhang: S.overhang, thickness: 0.6, soffit: S.soffit, pitch: 1.3 });
  if (S.mast) kit.latticeMast('Mast', [hw - 2.2, roof.box.y1, hd - 2.2], { height: 9, base: 1.4, top: 0.45, bays: 7 });
  kit.anchor('collar', 'dock', [-hw + 4, roof.box.y1, 0], { on: 'LabRoof' });

  kit.report();
  return root;
}
