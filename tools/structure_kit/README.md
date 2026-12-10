# Structure kit

Calls for dressing a structure model in [kiln](https://github.com/instruktlabs/kiln) quickly and the same way every
time (#2377, part of M32). The patterns come from the infrastructure concept art
(`assets/models/concepts/infrastructure/`): plinths, pilasters and fins, overhanging roof slabs on corbels, framed and
hooded openings, amber light strips. A trial, like `tools/kiln_spike/`: nothing here is wired into the game or cadkit.

## The calls

| Call | What it makes |
| --- | --- |
| `kit.mass(name, box, opts)` | A block: cut corners, a chamfered top edge, a stepped plinth |
| `kit.face(mass, side)` | A wall's frame. Every dressing call takes one |
| `kit.bays(face, opts)` | Where the clear bays between ribs fall, for centring openings |
| `kit.ribs(face, opts)` | Pilasters or fins at a pitch, with flared feet or sloped tops; skips openings |
| `kit.roofSlab(mass, opts)` | An overhanging slab with a fascia and corbels or ribs under it; returns a mass |
| `kit.opening(face, opts)` | A door, hatch, window slot or panel in a proud frame, with hood, lamp, bolts and hazard band; records a socket |
| `kit.lightStrip(face, opts)` | An emissive strip, level or upright, whole or dashed |
| `kit.drum(name, centre, opts)` | A round mass: a tank, a containment drum, a tapered stack, a stepped dome (by profile) |
| `kit.ribsAround(drum, opts)` | Flutes or fins round a drum |
| `kit.band(drum, opts)` | A collar: a cornice, a tank strap, a bolted flange |
| `kit.lampBand(drum, opts)` | A ring of lamps, on a dark collar or straight on the drum |
| `kit.gland(face, opts)` | A flanged, bolted port on a wall, with a socket; returns the point a cable starts from |
| `kit.cableRun(name, points, opts)` | A cable or pipe through points, with rounded corners, collars and concrete saddles near the ground |
| `kit.strut(name, from, to, opts)` | A round or square brace between two points, with landing pads |
| `kit.grille(face, opts)` | A barred intake or outfall, bars upright or level |
| `kit.report()` | Writes triangle counts by call, ribs left out for openings and the socket list into the GLB |

Each call's options are listed above it in `kit.js`. `demo_block.kiln.js` uses the wall calls and
`demo_works.kiln.js` the round masses, glands, cables, struts and grilles.

## Rules the kit keeps

- **Frame:** the game's site frame, x east, y up, the front toward -z, in metres. Sides are named as the floorplan
  programs name them: `south` is the front (-z), `north` the back, `east` +x, `west` -x.
- **On a wall:** `u` runs along it, 0 at the centre and positive to the right seen from outside; `v` is the height
  above the mass's floor; `w` is the distance out from the wall.
- **Materials are palette roles** (`concrete`, `concrete_dark`, `infra_metal`, `infra_metal_light`, `glass`,
  `hazard_stripe`, `infra_lamp_amber`, ...). Each material is named after its role, so the game's import gives it the
  shared role material. The preview colours are read from `assets/palette` when the program is assembled.
- **Parts:** one mesh per call and role, named `<mass>_<side>_<what>_<role>`, built in place.
- **Walls are never cut.** An opening is a leaf in a proud frame. `live: false` blanks it with a plate.
- **Sockets:** every opening adds an empty node `Socket_<kind>_<id>` at its centre on the wall, +Z out of the wall and
  +Y up. `kit.report()` also stores each socket's size, wall and state in the GLB root's `extras`; `sockets.mjs` prints
  both.

## Running it

A kiln program cannot import, so `assemble.mjs` pastes `kit.js` and the role table in place of the program's
`// @structure-kit` line. With a kiln workspace (`tools/kiln_spike/README.md`, "Running it") at `$WS`:

```bash
node tools/structure_kit/assemble.mjs tools/structure_kit/demo_block.kiln.js $WS/demo_block.js
(cd $WS && node kiln.mjs render demo_block.js --out demo_block.glb --json)
node tools/structure_kit/sockets.mjs $WS/demo_block.glb $WS/demo_block.sockets.json
blender -b --factory-startup --python-exit-code 1 -P tools/structure_kit/render_views.py -- $WS/demo_block.glb <out dir> tools/structure_kit/demo_views.json
```

Kiln's receipt lists triangles and warnings (faces on one plane, parts that overlap). The demo block is 2,928
triangles and the demo works 9,064, both with no warnings; kiln's notes about parts sharing space are expected, since dressing is sunk 5 cm into its
wall. `review/` holds the demos' renders (`demo_views.json`, `demo_works_views.json`).

## Limits

- Walls are upright: no battered walls. A drum takes ribs, bands and lamps, but no openings, glands or grilles.
- A cable's saddles assume level ground at one height; it does not follow terrain.
- A rib that would cross an opening is left out whole, not stopped above it.
- No UVs. The baked-wear route (`tools/kiln_spike/README.md`, the plant's look trial) unwraps and bakes afterwards.
- There are no tests: the check is the demo building without warnings, and the renders.

## Not built yet

`legs` (a row of stilts under a slab), `straps` (bolted steel straps over concrete), coffered soffits, and openings on
drums. Existing facility parts (cable gland, marker mast, readout housing, service hatch) are to be placed by socket,
not rebuilt here; `kit.gland` is the shell-side port, not a replacement for the cable gland part.
