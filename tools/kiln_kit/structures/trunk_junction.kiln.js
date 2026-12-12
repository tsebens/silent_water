// The trunk junction's vault (#2397), the field junction's larger sibling (`junction_breaker_hatch.png`,
// `junction_trunk_docked.png`): a 6 x 4 m concrete vault half-sunk in the seabed with chamfered shoulders and four
// portal ribs wrapped over it, a hooded breaker hatch with its lamp bar and a readout on the front, and a boss behind
// each of the five glands and the cube link. Dimensions from
// assets/models/facilities/trunk_junction/program.yaml; where the art disagrees, the program wins.
// Not built here, because the game's scene places them: the glands, the hatch's dark frame, leaf, handle and line
// lamps, the readout housing, the marker mast (it stands on the seabed beside the vault), the cube link conduit and
// the access cube. Built with the structure kit (tools/kiln_kit/kit.js), which build.py puts in front of this.
const meta = { name: 'Trunk junction', role: 'building' };

function build() {
  const root = createRoot('TrunkJunction');
  const kit = structureKit(root);

  // The vault: 6 x 4 m, sunk 1 m, 1.6 m proud; the east and west shoulders cut at 45 degrees.
  const vault = kit.mass('Vault', { x: [-3, 3], y: [-1, 1.6], z: [-2, 2] }, { chamfer: { across: 'x', size: 0.4 } });
  const south = kit.face(vault, 'south'), north = kit.face(vault, 'north');
  const east = kit.face(vault, 'east'), west = kit.face(vault, 'west');

  // Four portal ribs, west wall to east wall over the roof: one flush with each end wall and two between, clear of
  // the side glands (z 0.68).
  kit.ribsAround(vault, { across: 'x', at: [-1.86, -0.95, -0.1, 1.86], w: 0.28, proud: 0.13, y0: -0.3 });

  // Front: the breaker hatch (the scene's 1.2 x 0.9 m leaf in its 0.1 m dark frame) under a hood with a lamp bar,
  // and the readout. The four line lamps are the scene's, in a column east of the hatch.
  const hatch = kit.opening(south, { name: 'breaker_bay', kind: 'breaker_hatch', u: 0, y: 0.9, w: 1.4, h: 1.1,
    frame: 0.12, proud: 0.1, hood: { proud: 0.2, h: 0.1 }, backing: false });
  kit.lightStrip(south, { name: 'BreakerLamp', u: 0, y: hatch.y[1] - 0.05, w: 1.0, h: 0.05, out: [hatch.hood.proud, hatch.hood.proud + 0.02] });
  kit.opening(south, { name: 'readout', kind: 'readout_housing', u: -1.8, y: 1.1, w: 0.63, h: 0.48, frame: 0.05, proud: 0.05, sill: false });
  kit.hazard(south, { name: 'HazardW', u: [-2.9, -2.3], y: [0, 0.45] });
  kit.hazard(south, { name: 'HazardE', u: [2.2, 2.9], y: [0, 0.45] });
  // Cast seams across the bare panels, so the wall reads as poured in lifts.
  south.slab('FrontSeamE', [1.2, 2.98], [0.88, 0.9], [0, 0.012], 'concrete_dark');
  south.slab('FrontSeamW', [-1.4, -0.84], [0.5, 0.52], [0, 0.012], 'concrete_dark');
  // Where the cube link leaves the front.
  south.slab('cube_link_Boss', [1.12, 1.68], [0, 0.42], [0, 0.07], 'concrete_dark');
  kit.socket('cube_link', 'conduit', south.at(1.4, 0.1, 0), south.normal, [0.2, 0.2]);

  // A boss behind each gland: the wall thickened where the cable enters. The feed and out_2 share one.
  const boss = (F, name, u0, u1, sockets) => {
    F.slab(`${name}_Boss`, [u0, u1], [0, 0.95], [0, 0.08], 'concrete_dark');
    sockets.forEach(s => kit.socket(s[0], 'cable_gland', F.at(s[1], 0, 0), F.normal, [0.65, 0.69]));
  };
  boss(north, 'gland_feed', -2.02, -0.75, [['gland_feed_in', -1.5], ['gland_out_2', -1.27]]);
  boss(north, 'gland_out_3', 0.75, 1.79, [['gland_out_3', 1.27]]);
  boss(west, 'gland_out_1', 0.16, 1.2, [['gland_out_1', 0.68]]);
  boss(east, 'gland_out_4', 0.16, 1.2, [['gland_out_4', 0.68]]);

  // Back: buttress ribs with flared feet on the bare stretches.
  kit.ribs(north, { name: 'BackRib', at: [-2.5, -0.2, 0.3, 2.3], w: 0.3, proud: 0.12, y: [0, 1.35], foot: { h: 0.4, flare: 0.1 } });

  return root;
}
