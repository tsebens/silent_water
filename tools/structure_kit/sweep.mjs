// Build a parametric kit program over a list of variants and lay the results out on one sheet (#2377).
//   node tools/structure_kit/sweep.mjs <program.kiln.js> <variants.json> <kiln workspace> <out dir>
// variants.json: { "camera": { "eye", "target", "fov" }, "variants": [{ "name", "params": { ... } }] }, the camera in
// the site frame. Each variant is built with kiln (`--param k=v`), rendered once in Blender, and listed with its
// triangles and sockets. The workspace is the pinned kiln (`structure.py setup`: .asset_work/kiln) or a spike one. Writes <out dir>/<name>.glb, <name>.jpg, sheet.jpg and sweep.json. Needs node, blender and
// python3 with Pillow.
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const [program, variantsPath, workspace, outArg] = process.argv.slice(2);
if (!outArg) {
  console.error('usage: node sweep.mjs <program.kiln.js> <variants.json> <kiln workspace> <out dir>');
  process.exit(2);
}
const out = resolve(outArg);
mkdirSync(out, { recursive: true });
const spec = JSON.parse(readFileSync(variantsPath, 'utf8'));
const assembled = join(resolve(workspace), `sweep_${basename(program).replace(/\.kiln\.js$/, '')}.js`);
execFileSync('node', [join(here, 'assemble.mjs'), program, assembled], { stdio: 'inherit' });

const rows = [];
for (const v of spec.variants) {
  const glb = join(out, `${v.name}.glb`);
  // A spike workspace has kiln.mjs at its root; the pinned one (`structure.py setup`) has the kiln binary.
  const legacy = existsSync(join(resolve(workspace), 'kiln.mjs'));
  const exe = legacy ? 'node' : join(resolve(workspace), 'node_modules', '.bin', 'kiln');
  const args = [...(legacy ? ['kiln.mjs'] : []), 'render', assembled, '--out', glb, '--json'];
  for (const [k, val] of Object.entries(v.params ?? {})) args.push('--param', `${k}=${val}`);
  let receipt;
  try {
    receipt = JSON.parse(execFileSync(exe, args, { cwd: resolve(workspace), encoding: 'utf8', maxBuffer: 64 << 20 }));
  } catch (err) {
    rows.push({ name: v.name, params: v.params ?? {}, built: false, error: String(err.stdout || err.message).slice(0, 400) });
    console.log(`${v.name}: did not build`);
    continue;
  }
  const buf = readFileSync(glb);
  const gltf = JSON.parse(buf.subarray(20, 20 + buf.readUInt32LE(12)).toString('utf8'));
  const kit = gltf.nodes.find((n) => n.extras?.kit)?.extras.kit ?? {};
  const views = join(out, `${v.name}.views.json`);
  writeFileSync(views, JSON.stringify([{ name: v.name, ...spec.camera }]));
  execFileSync('blender', ['-b', '--factory-startup', '--python-exit-code', '1', '-P', join(here, 'render_views.py'), '--', glb, out, views],
    { env: { ...process.env, KIT_RES: spec.resolution ?? '800x450' }, stdio: 'ignore' });
  rows.push({ name: v.name, params: v.params ?? {}, built: true, tris: receipt.tris, warnings: receipt.warnings ?? [],
    sockets: (kit.sockets ?? []).length, ribsLeftOut: (kit.ribsLeftOut ?? []).length, size: receipt.bounds?.size?.map((x) => +x.toFixed(1)) });
  console.log(`${v.name}: ${receipt.tris} triangles, ${(kit.sockets ?? []).length} sockets, ${(receipt.warnings ?? []).length} warnings`);
}
writeFileSync(join(out, 'sweep.json'), `${JSON.stringify(rows, null, 2)}\n`);
execFileSync('python3', [join(here, 'sheet.py'), join(out, 'sweep.json'), out, join(out, 'sheet.jpg')], { stdio: 'inherit' });
if (rows.some((r) => !r.built)) process.exit(1);
