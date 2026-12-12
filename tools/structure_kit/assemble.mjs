// Paste the structure kit and the palette's role table into a kiln program (#2377).
//   node tools/structure_kit/assemble.mjs <program.kiln.js> <out.js>
// The program marks the place with a line `// @structure-kit`. Role colours and finishes are read from
// assets/palette, so a kiln preview shows the game's colours; the game itself replaces each material by its name.
import { readFileSync, writeFileSync, readdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(here, '..', '..');
const [src, out] = process.argv.slice(2);
if (!src || !out) {
  console.error('usage: node assemble.mjs <program.kiln.js> <out.js>');
  process.exit(2);
}

const hex = (r, g, b) => (Math.round(r * 255) << 16) | (Math.round(g * 255) << 8) | Math.round(b * 255);
const swatches = {};
for (const m of readFileSync(join(repo, 'assets/palette/palette.tres'), 'utf8').matchAll(/&"(\w+)": Color\(([\d.]+), ([\d.]+), ([\d.]+)/g)) {
  swatches[m[1]] = hex(+m[2], +m[3], +m[4]);
}
const roles = {};
const dir = join(repo, 'assets/palette/roles');
for (const file of readdirSync(dir).filter((f) => f.endsWith('.tres'))) {
  const text = readFileSync(join(dir, file), 'utf8');
  const get = (key) => text.match(new RegExp(`^${key} = (.+)$`, 'm'))?.[1];
  const name = (key) => get(key)?.match(/&"(\w+)"/)?.[1];
  const swatch = name('swatch');
  if (!swatch || swatches[swatch] === undefined) continue;
  const role = { color: swatches[swatch], roughness: +(get('roughness') ?? 0.8), metallic: +(get('metallic') ?? 0) };
  const glow = name('glow');
  if (glow && swatches[glow] !== undefined) {
    role.glow = swatches[glow];
    role.energy = +(get('emission_energy_multiplier') ?? 1);
  }
  roles[file.replace('.tres', '')] = role;
}

const program = readFileSync(src, 'utf8');
const marker = /^\/\/ @structure-kit\s*$/m;
if (!marker.test(program)) {
  console.error(`${src}: no "// @structure-kit" line`);
  process.exit(1);
}
const used = [...new Set([...readFileSync(join(here, 'kit.js'), 'utf8').matchAll(/'((?:concrete|infra|hazard|glass)\w*)'/g)].map((m) => m[1]))];
const extra = [...program.matchAll(/role: '(\w+)'/g)].map((m) => m[1]);
const table = {};
for (const r of new Set([...used, ...extra])) {
  if (!roles[r]) {
    console.error(`${src}: role '${r}' is not in assets/palette/roles`);
    process.exit(1);
  }
  table[r] = roles[r];
}
const kit = `const KIT_ROLES = ${JSON.stringify(table)};\n${readFileSync(join(here, 'kit.js'), 'utf8')}`;
writeFileSync(out, program.replace(marker, () => kit));
console.log(`${out}: ${Object.keys(table).length} roles`);
