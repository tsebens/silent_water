// Write the Godot scene for a baked structure-kit model (#2377): the baked GLB under a SurfaceMaterialMap
// (src/lab/surface_material_map.gd), and one Marker3D per socket under `Sockets`, +Z out of the wall, with the
// socket's record (kind, size, live, gauge, rise, rungs) as node metadata. The baker joins the model into one mesh and
// drops its empty nodes, so the sockets come from the kit's own GLB (sockets.mjs writes the list).
//   node tools/structure_kit/scene.mjs <scene.json> <sockets.json> <out.tscn>
// scene.json: { "root": "PowerPlantHallKit", "model": "res://…/model.glb",
//               "materials": { "<GLB material name>": "res://…/material.tres", … } }
import { readFileSync, writeFileSync } from 'node:fs';

const [specPath, socketsPath, out] = process.argv.slice(2);
if (!out) {
  console.error('usage: node scene.mjs <scene.json> <sockets.json> <out.tscn>');
  process.exit(2);
}
const spec = JSON.parse(readFileSync(specPath, 'utf8'));
const sockets = JSON.parse(readFileSync(socketsPath, 'utf8'));

const ext = [];
const add = (type, path) => {
  let i = ext.findIndex((e) => e.path === path);
  if (i < 0) i = ext.push({ type, path }) - 1;
  return `ExtResource("${i + 1}")`;
};
const script = add('Script', 'res://src/lab/surface_material_map.gd');
const model = add('PackedScene', spec.model);
const mats = Object.entries(spec.materials).map(([name, path]) => `&"${name}": ${add('Material', path)}`);

const num = (x) => String(+x.toFixed(4));
// A marker's basis: +Z along the socket's normal, +Y up (a socket on a roof keeps the model's axes).
const transform = (s) => {
  const [nx, ny, nz] = s.normal;
  const flat = Math.hypot(nx, nz);
  const z = flat > 1e-6 && Math.abs(ny) < 1e-6 ? [nx / flat, 0, nz / flat] : [0, 0, 1];
  const x = [z[2], 0, -z[0]];
  const y = [0, 1, 0];
  // Godot writes a basis by rows: x.x, y.x, z.x, x.y, …
  return [x[0], y[0], z[0], x[1], y[1], z[1], x[2], y[2], z[2], ...s.position].map(num).join(', ');
};

const lines = [`[gd_scene load_steps=${ext.length + 1} format=3]`, ''];
ext.forEach((e, i) => lines.push(`[ext_resource type="${e.type}" path="${e.path}" id="${i + 1}"]`));
lines.push('', `[node name="${spec.root}" type="Node3D"]`, `script = ${script}`,
  'materials = Dictionary[StringName, Material]({', mats.join(',\n'), '})', '',
  `[node name="Model" parent="." instance=${model}]`, '', '[node name="Sockets" type="Node3D" parent="."]');
for (const s of sockets) {
  lines.push('', `[node name="${s.name}" type="Marker3D" parent="Sockets"]`, `transform = Transform3D(${transform(s)})`,
    `metadata/kind = &"${s.kind}"`, `metadata/id = &"${s.id}"`);
  if (s.size) lines.push(`metadata/size = Vector2(${num(s.size[0])}, ${num(s.size[1])})`);
  if (s.live !== null) lines.push(`metadata/live = ${s.live}`);
  if (s.gauge) lines.push(`metadata/gauge = &"${s.gauge}"`);
  if (s.rise) lines.push(`metadata/rise = ${num(s.rise)}`);
  if (s.rungs) lines.push(`metadata/rungs = ${s.rungs}`);
}
writeFileSync(out, lines.join('\n') + '\n');
console.log(`${out}: ${Object.keys(spec.materials).length} materials, ${sockets.length} sockets`);
