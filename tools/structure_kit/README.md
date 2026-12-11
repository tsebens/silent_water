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
| `kit.gland(face, opts)` | Where a network cable joins: a low seat for the cable gland part and a socket. No cable |
| `kit.pipePort(face, opts)` | A flanged, bolted port where one of the structure's own pipes leaves a wall |
| `kit.pipeRun(name, points, opts)` | One of the structure's own pipes through points, with rounded corners, collars and saddles |
| `kit.legs(mass, opts)` | Stilts under a mass, posts or A-frames, splayed, each on a pad; returns the feet |
| `kit.foundation(mass, opts)` | The ground slab a mass or its legs stand on; returns a mass |
| `kit.cantilever(face, opts)` | A tier reaching out from a wall, haunched and ribbed underneath, with optional splayed struts; returns a mass |
| `kit.latticeMast(name, at, opts)` | A tapered steel lattice mast on a pad |
| `kit.gantry(name, a, b, opts)` | A steel truss beam on a splayed trestle at each end |
| `kit.tunnelPort(face, opts)` | A heavy concrete portal, blank until a tunnel is fitted, and its socket |
| `kit.mount(face, opts)` | A socket on a wall and nothing else: the place for an existing part or scene |
| `kit.ladder(face, opts)` | The place for the shared ladder asset (`assets/models/facility_parts/ladder`): a socket with its rise, taken to a whole number of 0.3 m rungs, and the rung count; nothing built |
| `kit.envelope(mass, opts)` | The room inside a mass, one box per level; recorded for layouts, not built |
| `kit.anchor(kind, id, at, opts)` | A socket that is not on a wall: where a mast or other existing part stands |
| `kit.strut(name, from, to, opts)` | A round or square brace between two points, with landing pads |
| `kit.grille(face, opts)` | A barred intake or outfall, bars upright or level |
| `kit.report()` | Writes triangle counts by call, ribs left out for openings and the socket list into the GLB |

Each call's options are listed above it in `kit.js`. `demo_block.kiln.js` uses the wall calls and
`demo_works.kiln.js` the round masses, glands, pipes, struts and grilles. `power_plant.kiln.js` is the power plant's
hall (#2364's concept and program) rebuilt with the kit: 69 lines against the hand-placed trial's 156.
`shell_lab.kiln.js` uses the support, reach and placement calls.

## Rules the kit keeps

- **Frame:** the game's site frame, x east, y up, the front toward -z, in metres. Sides are named as the floorplan
  programs name them: `south` is the front (-z), `north` the back, `east` +x, `west` -x.
- **On a wall:** `u` runs along it, 0 at the centre and positive to the right seen from outside; `v` is the height
  above the mass's floor; `w` is the distance out from the wall.
- **Materials are palette roles** (`concrete`, `concrete_dark`, `infra_metal`, `infra_metal_light`, `glass`,
  `hazard_stripe`, `infra_lamp_amber`, ...). Each material is named after its role, so the game's import gives it the
  shared role material. The preview colours are read from `assets/palette` when the program is assembled.
- **Parts:** one mesh per call and role, named `<mass>_<side>_<what>_<role>`, built in place.
- **Network cables are not modelled.** The network's construction routine lays them at runtime. A structure offers
  a gland socket (`Socket_gland_<id>`, +Z out along the cable, with the gland part's gauge recorded) and nothing more.
  `pipeRun` is for the structure's own fixed plumbing.
- **Where the kit stops.** Anything with behaviour, or that many structures share, is its own scene and the kit only
  marks its place: tunnel segments (`tunnelPort`), the docking collar (`mount` or `anchor`, kind `collar`; the scene is
  `assets/models/facility_parts/docking_collar`, placed with its +Z on the socket's), ladders (`ladder`: rung spacing,
  collision and the climb belong to the shared `assets/models/facility_parts/ladder`, which takes the socket's `rungs`), the cable gland, the marker
  mast, the readout housing and the service hatch. The scene that uses the model fits them on the sockets.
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
triangles, the demo works 7,448 and the power plant hall 6,792, all with no warnings; kiln's notes about parts sharing space are expected, since dressing is sunk 5 cm into its
wall. `review/` holds the renders (`demo_views.json`, `demo_works_views.json`, `power_plant_views.json`).

## One script, a range of shells

A program can declare its dimensions with kiln's `defineParams` (top of the file, before the kit's line).
`shell_lab.kiln.js` is a lab shell for the ledge's edge with ten of them: width, depth, height, levels, rib pitch,
overhang, the front tier's reach, stilt height, soffit kind and the mast. `sweep.mjs` builds a list of variants,
renders each from one camera and lays them out on a labelled sheet, with a `sweep.json` of triangles, sockets and
warnings:

```bash
node tools/structure_kit/sweep.mjs tools/structure_kit/shell_lab.kiln.js tools/structure_kit/shell_lab_variants.json $WS <out dir>
```

`review/shell_lab_sheet.jpg` is that sheet. It needs python3 with Pillow.

## Limits

- Walls are upright: no battered walls. A drum takes ribs, bands and lamps, but no openings, glands or grilles.
- A pipe's saddles assume level ground at one height; it does not follow terrain.
- A rib that would cross an opening is left out whole, not stopped above it.
- No UVs. The baked-wear route (`tools/kiln_spike/README.md`, the plant's look trial) unwraps and bakes afterwards.
- There are no tests: the check is the demo building without warnings, and the renders.

## Not built yet

Coffered soffits, bolted steel straps, openings on drums, and collision shapes.

## Baked concrete look (the power plant trial)

A kit model takes the plant's concrete route (`tools/kiln_spike/README.md`, "The power plant") unchanged, with one
addition: the prep step welds each part's vertices first (its fifth argument), because the kit's flat-shaded faces
have split vertices that the bevel would leave alone.

```
blender -b --factory-startup --python-exit-code 1 -P tools/kiln_spike/plant/prep_bake_bpy.py -- <kit.glb> <work> <stem> 0.06 0.001
blender -b --factory-startup --python-exit-code 1 -P tools/cadkit/cadkit/blender_bake_bpy.py -- <work>/<stem>_hi.glb <maps> --low <work>/<stem>.glb --size 4096 --edge-radius 0.06 --cage 0.03 --ray 0.15 --smooth-angle 30 --hi-smooth-angle 30
blender -b --factory-startup --python-exit-code 1 -P tools/kiln_spike/plant/bake_edges_bpy.py -- <work>/<stem>_hi.glb <maps>/<stem>.glb <maps>/<stem>_edges.png
node tools/structure_kit/sockets.mjs <kit.glb> <folder>/sockets.json
node tools/structure_kit/scene.mjs <folder>/scene.json <folder>/sockets.json <folder>/<stem>.tscn
```

The two bakes take about ten and eight minutes for the plant. The baker joins the model into one mesh and drops
its empty nodes, so `scene.mjs` puts the sockets back as `Marker3D` nodes under `Sockets` (with kind, size, live
and gauge as metadata) and writes the `SurfaceMaterialMap` from `scene.json`, which names a material for each role
in the GLB. The trial is `assets/models/facilities/power_plant/hall_kit/`: the kit-built hall with the plant's
concrete materials (copies bound to its own maps), beside the locked `hall/`, which the game still uses.

Limits found there:

- The kit has two concrete roles, so walls, pilasters, corbels and bands all take one concrete material. The
  hand-placed hall gives them two (panel-formed walls, cast trim). A per-call finish name would restore that.
- Corner pilasters stop at the wall's corner and leave a 0.5 m notch there, which bakes almost black.
