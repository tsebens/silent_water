// The hub junction's vault (#2424), the largest of the three junction vaults and the trunk junction's bigger
// sibling (`junction_breaker_hatch.png`, `junction_trunk_docked.png`): a 10 x 6 m concrete vault half-sunk in the
// seabed with chamfered shoulders and four portal ribs wrapped over it, a hooded breaker hatch with its lamp bar and a
// readout on the front, and a boss behind its seven heavy glands. Dimensions from
// assets/models/facilities/hub_junction/program.yaml; where the art disagrees, the program wins.
// The roof between the inner ribs is left flat and bare: the access cube stands there (z -1.4 to 1.4), and the marker
// mast stands on the roof's back east corner.
// Not built here, because the game's scene places them: the glands, the hatch's dark frame, leaf, handle and line
// lamps, the readout housing, the marker mast and the access cube. Built with the structure kit
// (tools/kiln_kit/kit.js), which structure.py puts in front of this.
const meta = { name: 'Hub junction', role: 'building' };

function build() {
  const root = createRoot('HubJunction');
  const kit = structureKit(root);

  // The vault: 10 x 6 m, sunk 1.2 m, 2.0 m proud; the east and west shoulders cut at 45 degrees.
  const vault = kit.mass('Vault', { x: [-5, 5], y: [-1.2, 2.0], z: [-3, 3] }, { chamfer: { across: 'x', size: 0.4 } });
  const south = kit.face(vault, 'south'), north = kit.face(vault, 'north');
  const east = kit.face(vault, 'east'), west = kit.face(vault, 'west');

  // Four portal ribs, west wall to east wall over the roof: one flush with each end wall and two between, clear of
  // the side glands (z 0.26 to 1.3), the cube's floor (z -1.4 to 1.4) and the mast (z 2.4).
  kit.ribsAround(vault, { across: 'x', at: [-2.84, -1.85, 1.85, 2.84], w: 0.32, proud: 0.15, y0: -0.3 });

  // Front: the breaker hatch (the scene's 1.6 x 1.0 m leaf in its 0.1 m dark frame) under a hood with a lamp bar,
  // and the readout. The six line lamps are the scene's, in a column east of the hatch.
  const hatch = kit.opening(south, { name: 'breaker_bay', kind: 'breaker_hatch', u: 0, y: 1.0, w: 1.8, h: 1.2,
    frame: 0.12, proud: 0.1, hood: { proud: 0.2, h: 0.1 }, backing: false });
  kit.lightStrip(south, { name: 'BreakerLamp', u: 0, y: hatch.y[1] - 0.05, w: 1.3, h: 0.05, out: [hatch.hood.proud, hatch.hood.proud + 0.02] });
  kit.opening(south, { name: 'readout', kind: 'readout_housing', u: -3.8, y: 1.1, w: 0.63, h: 0.48, frame: 0.05, proud: 0.05, sill: false });
  kit.hazard(south, { name: 'HazardW', u: [-4.9, -4.2], y: [0, 0.5] });
  kit.hazard(south, { name: 'HazardE', u: [4.2, 4.9], y: [0, 0.5] });
  // Cast seams across the bare panels, so the wall reads as poured in lifts.
  south.slab('FrontSeamE', [1.7, 4.98], [1.08, 1.1], [0, 0.012], 'concrete_dark');
  south.slab('FrontSeamW', [-3.3, -1.14], [0.55, 0.57], [0, 0.012], 'concrete_dark');
  south.slab('FrontSeamLow', [-4.98, 4.98], [0.02, 0.04], [0, 0.012], 'concrete_dark');

  // A boss behind each gland: the wall thickened where the cable enters. Neighbours on the back wall share one.
  const boss = (F, name, u0, u1, sockets) => {
    F.slab(`${name}_Boss`, [u0, u1], [0, 1.4], [0, 0.1], 'concrete_dark');
    sockets.forEach(s => kit.socket(s[0], 'cable_gland', F.at(s[1], 0, 0), F.normal, [1.04, 1.08]));
  };
  boss(north, 'gland_west', -4.2, -0.63, [['gland_trunk_2', -3.54], ['gland_feed_in', -2.5], ['gland_trunk_3', -1.29]]);
  boss(north, 'gland_east', 0.63, 4.2, [['gland_trunk_4', 1.29], ['gland_trunk_5', 3.54]]);
  boss(west, 'gland_trunk_1', 0.1, 1.46, [['gland_trunk_1', 0.78]]);
  boss(east, 'gland_trunk_6', 0.1, 1.46, [['gland_trunk_6', 0.78]]);

  // Back: buttress ribs with flared feet on the bare stretches.
  kit.ribs(north, { name: 'BackRib', at: [-4.6, 0, 4.6], w: 0.34, proud: 0.14, y: [0, 1.7], foot: { h: 0.45, flare: 0.12 } });

  return root;
}
