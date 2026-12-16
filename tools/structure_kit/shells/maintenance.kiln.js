// Station shell (M32.7, #2324): maintenance, a tall single storey with the workshop, dive locker and lock-out, life
// support sealed off at the back. Tunnel ports mid-wall on all four sides (the workshop runs across the middle), a
// roller door's frame on the front and a gantry on the roof. See `habitat.kiln.js` for what every shell keeps to.
const meta = { name: 'Maintenance shell (station)' };

const S = defineParams({
  width: { type: 'range', default: 18, min: 14, max: 21, step: 1, unit: 'm' },
  depth: { type: 'range', default: 16, min: 11, max: 21, step: 1, unit: 'm' },
  height: { type: 'range', default: 6, min: 5, max: 7.5, step: 0.5, unit: 'm' },
  rib: { type: 'choice', default: 'fins', options: ['fins', 'pilasters'] },
  rib_pitch: { type: 'range', default: 4, min: 3, max: 5.5, step: 0.2, unit: 'm' },
  front_port: { type: 'toggle', default: true, describe: 'A tunnel port on the front as well as the sides' },
  back_port: { type: 'toggle', default: true },
  gantry: { type: 'toggle', default: true },
  overhang: { type: 'range', default: 1.0, min: 0.6, max: 2.0, step: 0.2, unit: 'm' },
});

// @structure-kit

async function build() {
  const root = createRoot('MaintenanceShell');
  const kit = structureKit(root);
  const hw = S.width / 2, hd = S.depth / 2;

  const hall = kit.mass('Maintenance', { x0: -hw, x1: hw, z0: -hd, z1: hd, y0: -1.0, y1: S.height },
    { corner: 0.25, floor: 0, plinth: { out: 0.9, height: 0.6, steps: 2 } });
  kit.envelope(hall, { levels: 1 });
  const rib = S.rib === 'fins'
    ? { pitch: S.rib_pitch, width: 0.6, depth: 1.4, to: -0.4, slope: 0.8, foot: { flare: 0.35, height: 1.0 } }
    : { pitch: S.rib_pitch, width: 1.0, depth: 0.5, to: -0.6, foot: { flare: 0.3, height: 0.9 } };

  // Front: a high slot band, and a tunnel port or a heavy blanked equipment door mid-wall.
  const front = kit.face(hall, 'south');
  if (S.front_port) kit.tunnelPort(front, { id: 'south', at: [0, 0.3], live: false });
  else kit.opening(front, { id: 'equipment', kind: 'door', at: [0, 0.3], size: [3.6, 3.4], hood: true, lamp: true, hazard: true, live: false });
  kit.bays(front, rib).forEach((b, i) => {
    if (Math.abs(b.u) < 2.6) return;
    kit.opening(front, { id: `slot${i}`, kind: 'window', at: [b.u, S.height - 1.3], size: [Math.min(1.8, b.width - 0.8), 0.4], frame: 0.1 });
  });
  kit.lightStrip(front, { at: [0, S.height - 0.5], length: S.width - 1.2, dash: { on: 1.2, gap: 0.6 } });
  kit.ribs(front, rib);

  // Sides: tunnel ports mid-wall; the lock-out's hatch to the sea on the west, toward the front.
  for (const side of ['east', 'west']) {
    const f = kit.face(hall, side);
    kit.tunnelPort(f, { id: side, at: [0, 0.3], live: false });
    if (side === 'west') kit.opening(f, { id: 'lockout', kind: 'hatch', at: [-f.width / 2 + 2.2, 0.6], size: [1.0, 1.4], hood: true, lamp: 'infra_lamp_amber' });
    kit.ribs(f, rib);
  }

  // Back: a tunnel port or not, the power cable's gland, the readout.
  const back = kit.face(hall, 'north'), bb = kit.bays(back, rib);
  if (S.back_port) kit.tunnelPort(back, { id: 'north', at: [0, 0.3], live: false });
  kit.gland(back, { id: 'power', at: [bb[0].u, 1.0], gauge: 'hub' });
  kit.mount(back, { kind: 'readout', id: 'status', at: [bb[bb.length - 1].u, 1.4], size: [0.6, 0.45] });
  kit.ribs(back, rib);

  const roof = kit.roofSlab(hall, { overhang: S.overhang, thickness: 0.7, soffit: 'ribs', pitch: 1.4 });
  if (S.gantry) kit.gantry('Gantry', [-hw + 1.5, roof.box.y1, -hd + 2], [hw - 1.5, roof.box.y1, -hd + 2], { height: 3.5 });

  kit.report();
  root.userData.station = { kind: 'maintenance', support: 'ground', footprint: { x0: -hw, x1: hw, z0: -hd, z1: hd }, levels: 1,
    site_tags: ['flat'] };
  return root;
}
