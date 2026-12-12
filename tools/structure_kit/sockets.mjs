// Print what the structure kit recorded in a GLB (#2377): its sockets, triangle counts and any ribs left out.
//   node tools/structure_kit/sockets.mjs <model.glb> [out.json]
// A socket is a node named `Socket_<kind>_<id>`: its position is the opening's centre on the wall and its +Z points
// out of the wall. `kit.report()` stores the sockets' sizes and the counts in the root node's extras. Writes the
// socket list as JSON when given a path.
import { readFileSync, writeFileSync } from 'node:fs';

const [glb, out] = process.argv.slice(2);
if (!glb) {
  console.error('usage: node sockets.mjs <model.glb> [out.json]');
  process.exit(2);
}
const buf = readFileSync(glb);
if (buf.readUInt32LE(0) !== 0x46546c67) throw new Error(`${glb}: not a GLB`);
const gltf = JSON.parse(buf.subarray(20, 20 + buf.readUInt32LE(12)).toString('utf8'));
const nodes = gltf.nodes ?? [];
const kit = nodes.find((n) => n.extras?.kit)?.extras.kit ?? {};
const recorded = new Map((kit.sockets ?? []).map((s) => [s.name, s]));

const round = (x) => +x.toFixed(4);
const sockets = [];
for (const node of nodes) {
  const m = /^Socket_([a-z]+)_(\w+)$/.exec(node.name ?? '');
  if (!m) continue;
  const [x, y, z, w] = node.rotation ?? [0, 0, 0, 1];
  // The node's +Z axis under its rotation.
  const normal = [2 * (x * z + w * y), 2 * (y * z - w * x), 1 - 2 * (x * x + y * y)].map(round);
  const r = recorded.get(node.name) ?? {};
  sockets.push({ name: node.name, kind: m[1], id: m[2], position: (node.translation ?? [0, 0, 0]).map(round), normal,
    size: r.size ?? null, live: r.live ?? null, mass: r.mass ?? null, side: r.side ?? null,
    ...(r.gauge ? { gauge: r.gauge } : {}), ...(r.rise ? { rise: r.rise } : {}), ...(r.rungs ? { rungs: r.rungs } : {}) });
}
for (const s of sockets) {
  const size = s.size ? `${s.size[0]} x ${s.size[1]} m` : 'size not recorded';
  console.log(`${s.name.padEnd(24)} ${String(s.side ?? '').padEnd(6)} at ${s.position.join(', ').padEnd(22)} ${size}${s.live === false ? '  blanked' : ''}`);
}
console.log(`${sockets.length} sockets`);
if (kit.tris) console.log(`triangles: ${Object.entries(kit.tris).map(([k, v]) => `${k} ${v}`).join(', ')}`);
for (const e of kit.envelopes ?? []) console.log(`envelope ${e.mass} level ${e.level}: x ${e.x0}..${e.x1}, z ${e.z0}..${e.z1}, y ${e.y0}..${e.y1}`);
for (const r of kit.ribsLeftOut ?? []) console.log(`rib left out for an opening: ${r.wall} wall at u = ${r.u}`);
if (out) writeFileSync(out, `${JSON.stringify(sockets, null, 2)}\n`);
