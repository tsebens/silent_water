// The field junction's vault (#2394), after `junction_field.png`: a low concrete vault half-sunk in the seabed with
// chamfered shoulders, four portal ribs wrapped over it, a hooded breaker hatch and a readout on the front, the lead
// socket on the east end and a boss behind each gland. Dimensions from
// assets/models/facilities/field_junction/program.yaml; where the art disagrees, the program wins (the art has the
// hatch on an end wall; the program has it on the long front).
// Not built here, because the game's scene places them: the glands, the breaker hatch's leaf, the readout housing
// and the marker mast. Built with the structure kit (tools/kiln_kit/kit.js), which build.py puts in front of this.
const meta = { name: 'Field junction', role: 'building' };

function build() {
  const root = createRoot('FieldJunction');
  const kit = structureKit(root);

  // The vault: 4 x 3 m, sunk 0.8 m, 1.4 m proud; the east and west shoulders cut at 45 degrees.
  const vault = kit.mass('Vault', { x: [-2, 2], y: [-0.8, 1.4], z: [-1.5, 1.5] }, { chamfer: { across: 'x', size: 0.32 } });
  const south = kit.face(vault, 'south'), north = kit.face(vault, 'north');
  const east = kit.face(vault, 'east'), west = kit.face(vault, 'west');

  // Four portal ribs, west wall to east wall over the roof: one at each end wall (flush with it) and two between,
  // clear of the glands (z 0.75), the lead socket (z -0.95) and the mast on the roof (z 0.9).
  kit.ribsAround(vault, { across: 'x', at: [-1.38, -0.38, 0.22, 1.38], w: 0.24, proud: 0.11, y0: -0.3 });

  // Front: the breaker hatch (1.0 x 0.8 m leaf, placed by the scene) under a hood with its lamp bar, and the readout.
  const hatch = kit.opening(south, { name: 'breaker_bay', kind: 'service_hatch', u: 0, y: 0.9, w: 1.0, h: 0.8,
    frame: 0.11, proud: 0.09, hood: { proud: 0.17, h: 0.1 } });
  kit.lightStrip(south, { name: 'BreakerLamp', u: 0, y: hatch.y[1] - 0.05, w: 0.7, h: 0.045, out: [hatch.hood.proud, hatch.hood.proud + 0.02] });
  kit.opening(south, { name: 'readout', kind: 'readout_housing', u: -1.2, y: 1.1, w: 0.626, h: 0.476, frame: 0.05, proud: 0.05, sill: false });
  // Hazard plates at the front's feet, either side of the hatch.
  kit.hazard(south, { name: 'HazardW', u: [-1.9, -1.45], y: [0, 0.42] });
  kit.hazard(south, { name: 'HazardE', u: [1.2, 1.9], y: [0, 0.42] });
  // A cast seam across the front's east panel, so the bare wall reads as poured in lifts.
  south.slab('FrontSeam', [0.72, 1.98], [0.78, 0.8], [0, 0.012], 'concrete_dark');

  // East end: the lead socket (an octagonal housing with a dark bore) in a framed opening under a lamp bar.
  const lead = kit.opening(east, { name: 'lead_socket', kind: 'lead_socket', u: -0.95, y: 0.9, w: 0.42, h: 0.42,
    frame: 0.07, proud: 0.06, hood: { proud: 0.12, h: 0.07 } });
  kit.part('SocketHousing', cylinderOnAxis(east.at(-0.95, 0.9, 0.05), [1, 0, 0], 0.175, 0.09, { segments: 8 }), 'infra_metal');
  kit.part('SocketBore', cylinderOnAxis(east.at(-0.95, 0.9, 0.1), [1, 0, 0], 0.12, 0.03, { segments: 8 }), 'trim_black');
  kit.lightStrip(east, { name: 'SocketLamp', u: -0.95, y: lead.y[1] - 0.035, w: 0.4, h: 0.04, out: [0.12, 0.14] });

  // A boss behind each gland (feed in at the back, out west, out east): the wall thickened where the cable enters.
  const boss = (F, name, u) => {
    F.slab(`${name}_Boss`, [u - 0.36, u + 0.36], [0, 0.62], [0, 0.07], 'concrete_dark');
    kit.socket(name, 'cable_gland', F.at(u, 0, 0), F.normal, [0.39, 0.43]);
  };
  boss(north, 'gland_feed_in', -1);
  boss(west, 'gland_out_w', 0.75);
  boss(east, 'gland_out_e', 0.75);

  // Back: two buttress ribs with flared feet on the bare stretch east of the feed gland.
  kit.ribs(north, { name: 'BackRib', at: [0.15, 1.05], w: 0.26, proud: 0.1, y: [0, 1.3], foot: { h: 0.35, flare: 0.08 } });

  // The mast's seat on the roof.
  kit.block('MastSeat', [1.15, 1.65], [1.4, 1.46], [0.65, 1.15], 'concrete_dark');
  kit.socket('marker_mast', 'marker_mast', [1.4, 1.4, 0.9], [0, 1, 0], [0.5, 0.5]);

  return root;
}
