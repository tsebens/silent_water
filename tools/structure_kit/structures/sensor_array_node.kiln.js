// The sensor array's node building (#2427), from the site's program
// (assets/models/facilities/sensor_array/program.yaml, draft 2) and its concept
// (assets/models/concepts/infrastructure/sensor_array/concept/sensor_array_node_detail.png): a ribbed concrete vault
// under a thin roof cap, on a broad chamfered plinth, with the steel cable bay against its west wall.
// In the game's site frame (x east, y up, the front toward -z). The service hatches (data coil, power cell, reset
// panel, cable splice) are the shared `service_hatch` part on the mount sockets; the beacon mast stands on the roof at
// its anchor. The posts, cables, work lights and the mast are the site scene's.
const meta = { name: 'Sensor array node' };

// @structure-kit

async function build() {
  const root = createRoot('SensorArrayNode');
  const kit = structureKit(root);

  // ---- Plinth: 10 x 8 m, 1 m proud, its top edge chamfered.
  kit.mass('Plinth', { x0: -5, x1: 5, z0: -4, z1: 4, y0: -0.4, y1: 1.0 }, { chamfer: 0.1, role: 'concrete_dark', floor: 0 });

  // ---- Node: 7 x 5 m on the plinth, 3.5 m to the top of its roof cap.
  const node = kit.mass('Node', { x0: -3.5, x1: 3.5, z0: -2.5, z1: 2.5, y0: 0.9, y1: 4.3 }, { floor: 1.0 });
  const rib = { width: 0.3, depth: 0.2, foot: { flare: 0.08, height: 0.35 } };
  const hatch = [1.0, 0.8];

  // Front (on the south wall u = -x): the data coil's hatch and the power cell's bay.
  const front = kit.face(node, 'south');
  kit.mount(front, { kind: 'hatch', id: 'data_coil', at: [0, 1.4], size: hatch });
  kit.mount(front, { kind: 'hatch', id: 'power_cell', at: [2.5, 1.0], size: hatch });
  kit.ribs(front, { ...rib, at: [-3.3, -1.5, 1.5, 3.3] });
  kit.ribs(kit.face(node, 'north'), { ...rib, at: [-3.3, -1.5, 1.5, 3.3] });

  // East: the reset panel between the middle ribs.
  const east = kit.face(node, 'east');
  kit.mount(east, { kind: 'hatch', id: 'reset_panel', at: [0, 1.2], size: hatch });
  kit.ribs(east, { ...rib, at: [-2.3, -1.2, 1.2, 2.3] });
  // West: the cable bay stands between the end ribs.
  kit.ribs(kit.face(node, 'west'), { ...rib, at: [-2.3, 2.3] });

  // ---- Roof cap, 0.2 m proud all round, with an amber strip along its front and back edges.
  const roof = kit.roofSlab(node, { overhang: 0.2, thickness: 0.2, chamfer: 0.05, soffit: 'none', fascia: false });
  kit.lightStrip(kit.face(roof, 'south'), { at: [0, 0.07], length: 7.0, thick: 0.07, proud: 0.03 });
  kit.lightStrip(kit.face(roof, 'north'), { at: [0, 0.07], length: 7.0, thick: 0.07, proud: 0.03 });

  // ---- Cable bay: a steel box against the west wall, where the post cables come up into the node.
  const bay = kit.mass('CableBay', { x0: -5, x1: -3.5, z0: -2, z1: 2, y0: 0.9, y1: 2.6 }, { chamfer: 0.06, role: 'infra_metal', floor: 1.0 });
  const bayFace = kit.face(bay, 'west');
  kit.mount(bayFace, { kind: 'hatch', id: 'cable_splice', at: [0, 0.6], size: hatch });
  kit.ribs(bayFace, { at: [-1.2, 1.2], width: 0.2, depth: 0.06, role: 'infra_metal_light' });

  // ---- Where the beacon mast stands, on the roof.
  kit.anchor('mast', 'node_mast', [2.5, roof.box.y1, 1.5], { on: 'NodeRoof' });

  kit.report();
  return root;
}
