// Structure kit demo (#2377): a small works that uses the second batch of calls: round masses and their dressing,
// glands and cable runs, struts and grilles. Not a game asset.
const meta = { name: 'Structure kit demo works' };

// @structure-kit

async function build() {
  const root = createRoot('DemoWorks');
  const kit = structureKit(root);

  const hall = kit.mass('Hall', { x0: -9, x1: 9, z0: -6, z1: 6, y0: -1.0, y1: 6.0 }, { corner: 0.2, plinth: { out: 0.6, height: 0.4 } });
  const pil = { pitch: 3.4, width: 1.0, depth: 0.45, to: -0.8, foot: { flare: 0.3, height: 0.8 } };

  const front = kit.face(hall, 'south');
  const bay = kit.bays(front, pil);
  kit.opening(front, { id: 'hatch', kind: 'hatch', at: [bay[1].u, 0.9], size: [1.3, 1.3], hood: true, lamp: true, hazard: true });
  kit.opening(front, { id: 'door', kind: 'door', at: [bay[3].u, 0.4], size: [1.3, 2.1], hood: true, lamp: true });
  kit.ribs(front, pil);

  // East: the intake. West: the outfall, with level bars.
  const east = kit.face(hall, 'east'), west = kit.face(hall, 'west');
  kit.grille(east, { id: 'intake', at: [0, 0.6], size: [5.0, 2.6], pitch: 0.45 });
  kit.ribs(east, pil);
  kit.grille(west, { id: 'outfall', at: [1.5, 0.5], size: [3.0, 1.4], pitch: 0.3, level: true });
  kit.ribs(west, pil);

  // Back: two glands and the cables that leave them along the seabed.
  const back = kit.face(hall, 'north');
  const bbay = kit.bays(back, pil);
  for (const [i, k, far] of [[1, 1, [-26, 30]], [2, 3, [24, 34]]]) {
    const port = kit.gland(back, { id: `hub${i}`, at: [bbay[k].u, 1.1], radius: 0.5, length: 0.8 });
    const [x, y, z] = port.tip;
    kit.cableRun(`Cable${i}`, [port.tip, [x, y, z + 2.5], [x + far[0] * 0.15, 0.25, z + 7], [far[0], 0.25, far[1]]],
      { radius: 0.2, bend: 2.5, collars: 1.6, saddles: 5 });
  }
  kit.ribs(back, pil);

  const roof = kit.roofSlab(hall, { overhang: 1.3, thickness: 0.7, soffit: 'corbels', pitch: 1.4 });
  const eaves = kit.face(roof, 'south');
  kit.lightStrip(eaves, { at: [0, 0.07], length: eaves.width - 1.0, dash: { on: 1.6, gap: 0.5 } });
  const top = roof.box.y1;

  // The containment drum: a base ring, flutes, a cornice, a lamp ring and a stepped dome.
  const cont = kit.drum('Containment', { x: -3.5, z: 0, r: 4.6, y0: top, y1: top + 5.2 });
  kit.band(cont, { at: 0.35, height: 0.7, out: 0.45, chamfer: 0.15 });
  kit.ribsAround(cont, { count: 24, width: 0.5, depth: 0.28, from: 0.7, to: -0.5 });
  kit.band(cont, { at: 5.0, height: 0.5, out: 0.5, chamfer: 0.12 });
  kit.lampBand(cont, { at: 4.2, count: 24, height: 0.22, start: 7.5, collar: false, fill: 0.45 });
  kit.drum('Dome', { x: -3.5, z: 0 }, { profile: [[4.9, top + 5.2], [4.4, top + 5.5], [4.4, top + 6.2], [3.7, top + 6.4], [3.4, top + 6.9], [2.4, top + 7.3], [1.2, top + 7.5], [0, top + 7.55]] });

  // The vent stack: tapered, with a foot, a strap, a lamp ring under its cap, and two stays down to the roof.
  const sx = 5.5, sz = 2.5;
  const stack = kit.drum('Stack', { x: sx, z: sz, r: 0.9, y0: top, y1: top + 11 }, { segments: 20,
    profile: [[1.3, top], [1.2, top + 0.7], [0.95, top + 0.7], [0.85, top + 10.6], [1.2, top + 10.6], [1.1, top + 11]] });
  kit.band(stack, { at: 6.0, height: 0.3, out: 0.08, role: 'infra_metal', bolts: 8 });
  kit.lampBand(stack, { at: 10.2, count: 8, height: 0.25, out: 0.06, fill: 0.7 });
  kit.strut('StackStayA', [sx, top + 6.0, sz], [sx + 2.6, top + 0.15, sz - 5.0], { radius: 0.16, pads: 'b' });
  kit.strut('StackStayB', [sx, top + 6.0, sz], [sx + 2.6, top + 0.15, sz + 2.6], { radius: 0.16, pads: 'b' });

  // A pair of tanks on the ground beside the hall, strapped, and a square brace as an A-frame's leg.
  for (const [i, tz] of [[1, -3], [2, 1.5]]) {
    const tank = kit.drum(`Tank${i}`, { x: -14, z: tz }, { segments: 20, role: 'infra_metal_light',
      profile: [[1.6, -0.3], [1.6, 3.2], [1.2, 3.9], [0.5, 4.1], [0.5, 4.5], [0, 4.5]] });
    kit.band(tank, { at: 1.8, height: 0.6, out: 0.14, role: 'concrete', bolts: 10 });
  }
  kit.strut('RoofBrace', [-10.2, top + 0.1, -7.2], [-12.4, 0.2, -9.6], { section: [0.5, 0.7], role: 'concrete', pads: 'b', pad: { size: 1.6, height: 0.5 } });

  kit.report();
  return root;
}
