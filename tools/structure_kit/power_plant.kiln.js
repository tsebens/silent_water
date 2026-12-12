// Power plant hall, rebuilt with the structure kit (#2377) from the plant's program
// (assets/models/facilities/power_plant/program.yaml, draft 2) and its concept. A trial beside the hand-placed kiln
// model of #2364, in the game's site frame (x east, y up, the front toward -z). The access cube and the sub are their
// own assets. The network lays the hub cables at runtime from the two gland sockets; the marker mast, the readout
// and the cable glands are existing parts that mount on sockets.
const meta = { name: 'Power plant hall (structure kit)' };

// @structure-kit

async function build() {
  const root = createRoot('PowerPlantHall');
  const kit = structureKit(root);

  // ---- Hall: 22 x 14, half-sunk, pilasters with flared feet round all four walls.
  const hall = kit.mass('Hall', { x0: -11, x1: 11, z0: -7, z1: 7, y0: -1.5, y1: 7.8 });
  const pil = { width: 1.1, depth: 0.5, to: -0.9, foot: { flare: 0.3, height: 1.0 } };
  const long = { ...pil, at: [-10.45, -6.6, -2.4, 2.4, 6.6, 10.45] }, short = { ...pil, at: [-6.45, -2.4, 2.4, 6.45] };

  // Front (on the south wall u = -x): the personnel hatch, the breaker bay's hatch and the readout's seat.
  const front = kit.face(hall, 'south');
  kit.opening(front, { id: 'plant_hatch', kind: 'hatch', at: [5, 0.25], size: [1.3, 1.7], hood: true, lamp: true });
  kit.opening(front, { id: 'breaker_bay', kind: 'hatch', at: [-5, 0.25], size: [1.3, 1.45], hood: true, lamp: true, hazard: true });
  kit.opening(front, { id: 'readout', kind: 'panel', at: [8.3, 0.65], size: [0.9, 0.95], lamp: true });
  kit.ribs(front, long);
  kit.ribs(kit.face(hall, 'north'), { ...long, at: [-10.45, -6.6, 6.6, 10.45] });   // the annex stands between
  kit.ribs(kit.face(hall, 'east'), { ...short, at: [-6.45, 6.45] });                // the intake stands between
  kit.ribs(kit.face(hall, 'west'), { ...short, at: [-6.45, -2.4, 6.45] });          // on the west wall u = z; clear of the outfall

  // ---- Roof slab, 1.5 m proud all round, on corbels.
  const roof = kit.roofSlab(hall, { overhang: 1.5, thickness: 0.7, chamfer: 0.12, soffit: 'corbels', pitch: 1.3,
    bracket: { width: 0.32, drop: 1.6, lip: 0.3 } });
  const top = roof.box.y1;

  // ---- Containment: a base ring, a fluted drum, a cornice and a stepped dome.
  const cont = kit.drum('Containment', { x: -4, z: 0, r: 5.75, y0: top, y1: top + 6.1 }, { segments: 48 });
  kit.band(cont, { at: 0.4, height: 0.8, out: 0.7, chamfer: 0.2 });
  kit.ribsAround(cont, { count: 28, width: 0.55, depth: 0.45, from: 0.8, to: -0.3 });
  kit.band(cont, { at: 6.4, height: 0.6, out: 0.6, chamfer: 0.15 });
  kit.drum('Dome', { x: -4, z: 0 }, { segments: 48, profile: [[5.9, top + 6.7], [5.6, top + 7.0], [5.5, top + 7.0], [4.7, top + 7.9],
    [4.7, top + 7.9], [4.2, top + 8.15], [4.15, top + 8.15], [3.9, top + 8.6], [3.3, top + 9.0], [2.3, top + 9.3], [1.1, top + 9.45], [0, top + 9.48]] });

  // ---- Vent stack: foot, shaft, strap, amber lamp ring, steel cap, and two stays to the roof.
  const stack = kit.drum('Stack', { x: 7, z: 3, r: 1.0 }, { segments: 24,
    profile: [[1.45, top], [1.35, top + 0.7], [1.05, top + 0.7], [1.0, top + 11.9]] });
  kit.band(stack, { at: 6.7, height: 0.35, out: 0.12 });
  kit.lampBand(stack, { at: 11.75, count: 8, height: 0.3, out: 0.1, fill: 0.75 });
  kit.drum('StackCap', { x: 7, z: 3 }, { segments: 24, role: 'infra_metal', profile: [[1.3, top + 11.9], [1.45, top + 12.25], [1.3, top + 12.25]] });
  kit.strut('StackStayFront', [7, top + 6.7, 3], [9.6, top + 0.1, -1.2], { radius: 0.22, pads: 'b' });
  kit.strut('StackStayBack', [7, top + 6.7, 3], [9.6, top + 0.1, 6.0], { radius: 0.22, pads: 'b' });

  // ---- Intake (east) and outfall (west): grilled boxes against the hall.
  const intake = kit.mass('Intake', { x0: 11, x1: 13.5, z0: -3, z1: 3, y0: -0.5, y1: 3.0 }, { chamfer: 0.15, role: 'concrete_dark' });
  kit.grille(kit.face(intake, 'east'), { id: 'intake', at: [0, 0.3], size: [5.2, 2.3], pitch: 0.6 });
  const outfall = kit.mass('Outfall', { x0: -13.5, x1: -11, z0: 1, z1: 5, y0: -0.5, y1: 2.0 }, { chamfer: 0.15, role: 'concrete_dark' });
  kit.grille(kit.face(outfall, 'west'), { id: 'outfall', at: [0, 0.3], size: [3.2, 1.3], pitch: 0.26, level: true });

  // ---- Switchyard annex at the back, half-sunk, with the two hub glands' seats and sockets.
  const annex = kit.mass('Annex', { x0: -5, x1: 5, z0: 7, z1: 10.5, y0: -1.0, y1: 2.6 });
  kit.roofSlab(annex, { overhang: 0.2, thickness: 0.25, chamfer: 0.06, soffit: 'none', fascia: false });
  const yard = kit.face(annex, 'north');
  kit.gland(yard, { id: 'out_1', at: [-2, 0.8], gauge: 'hub' });
  kit.gland(yard, { id: 'out_2', at: [2, 0.8], gauge: 'hub' });

  // ---- Where the marker mast stands, on the roof's front-east corner.
  kit.anchor('mast', 'marker', [9.6, top, -6.0], { on: 'HallRoof' });

  kit.report();
  return root;
}
