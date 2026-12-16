# Structure kit

Calls for dressing a structure model in [kiln](https://github.com/instruktlabs/kiln) quickly and the same way every
time (#2377, part of M32). The patterns come from the infrastructure concept art
(`assets/models/concepts/infrastructure/`): plinths, pilasters and fins, overhanging roof slabs on corbels, framed and
hooded openings, amber light strips. `structure.py` builds and bakes a structure into a game asset ("From program to game asset", below).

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
  A site's own cables are laid the same way, between two glands (`docs/asset_process.md`, 10.6).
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

## Station shells

The station generator's structure shells (M32.7, [`docs/station_generation.md`](../../docs/station_generation.md),
"Offline work") are programs in `shells/`, one per kind, each with a `<kind>_variants.json` sweep. `shells.py`
drives them:

```bash
python3 tools/structure_kit/shells.py sweep [kind ...]   # contact sheets, into .asset_work/shells/sweeps/<kind>/
python3 tools/structure_kit/shells.py build [shell ...]  # the kept shells (shells/shells.yaml): GLB, record, library
python3 tools/structure_kit/shells.py check              # every kept shell built from its current program
```

A shell program sets `root.userData.station` (kind, support, footprint centred on the origin, levels, overhang,
site tags), which kiln carries into the GLB's extras next to the kit's report. It stops at its floor. `build` writes
`assets/models/facilities/station_shells/<id>/<id>.glb` and `<id>.station.json`, then runs `tools/station_shells.gd`
(the records into `assets/station_gen/library.tres`) and `tools/station_fit.gd --write`. The shells are not baked
yet: their models carry plain palette roles.

## Limits

- Walls are upright: no battered walls. A drum takes ribs, bands and lamps, but no openings, glands or grilles.
- A pipe's saddles assume level ground at one height; it does not follow terrain.
- A rib that would cross an opening is left out whole, not stopped above it.
- No UVs from kiln. `structure.py build` unwraps and bakes afterwards.
- There are no tests: the check is the demo building without warnings, and the renders.

## Not built yet

Coffered soffits, bolted steel straps, openings on drums, and collision shapes.

## From program to game asset

`structure.py` takes a structure from its kiln program to a baked game asset in one command, with every
structure's settings in `structures.yaml` (#2423). Nothing is run by hand, so two structures cannot drift apart in
how they were baked, and a look change reaches every asset.

```bash
python3 tools/structure_kit/structure.py setup                   # once: the pinned kiln, into .asset_work/kiln
python3 tools/structure_kit/structure.py model <slug> --views    # the kiln model only: seconds, for shaping
python3 tools/structure_kit/structure.py build <slug>            # model, prep, bake, materials, scene, stamp
godot --headless --path . --import
python3 tools/structure_kit/structure.py review <slug>           # Godot renders to <asset>/review/<stem>_review.jpg
python3 tools/structure_kit/structure.py check                   # is every committed asset current?
```

It needs node, Blender 4.5, python3 with PyYAML and Pillow, and (for `review`) Godot with `xvfb-run` and a Vulkan
driver. Work files go to the git-ignored `.asset_work/structures/<slug>/`.

**Adding a structure.** Write `<name>.kiln.js`, add an entry to `structures.yaml` (program, asset folder), shape it
with `model --views`, then `build`, import, `review`. The scene that uses it (a cadkit site script) instances
`<asset>/<stem>.tscn` and fits the shared parts on its sockets.

**What `build` writes** into the asset folder: `<stem>.glb` (one joined mesh, UVs, a surface per palette role),
`maps/<stem>_{normal,ao,edges}.png`, `materials/*.tres`, `<stem>.tscn` (the model under a `SurfaceMaterialMap`, with a
`Marker3D` per socket under `Sockets`: +Z out of the wall, and kind, size, live, gauge, rise and rungs as metadata),
`<stem>.sockets.json` and `<stem>.report.json` (bounds, triangles by role, warnings, the stamp). The baker joins
the model into one mesh and drops its empty nodes, which is why the sockets are written again as markers.

**The settings that are data** (`structures.yaml`, per structure, over the file's defaults):

| Setting | What it changes |
| --- | --- |
| `bake.bevel_m` | The high-poly's edge bevel: how round the arrises bake into the normal map. 3 cm for a vault, 6 cm for a hall |
| `bake.edge_m` | The edge mask's radius: how far wear reaches in from an edge. About a twentieth of the structure's height |
| `bake.size` | The maps' side in pixels: 2048 up to about 10 m, 4096 for a building |
| `bake.cage_m`, `ray_m`, `weld_m`, `smooth_deg` | The baker's cage, ray reach, vertex weld and smoothing angle; rarely changed |
| `materials.<role>` | `look: <name>` binds a look from `assets/palette/looks` to this asset's maps (a `MaterialInstance`, `docs/palette.md`). `repeat_m: <metres>` with it, for a look that tiles its surface textures per UV unit (`painted_steel` and the others on `wear_blend.gdshader`), sets the instance's `tile` so one repeat is that many metres on this structure: without it a structure's paint is magnified by its size (a 57 m atlas shows a hatch's paint 23 times too large). By default `concrete` takes `concrete_cast` and `concrete_dark` takes `concrete_cast_dark`. `copy: <path>` (rarely needed) copies another asset's wear material and binds the copy to this asset's maps. A role not listed, and without a default, takes its role material |

**Materials without a bake.** `structure.py materials <slug>` rewrites the materials and the scene from the manifest
and leaves the mesh and maps alone (`--all` for every structure). Use it after changing a `materials` entry.
Tuning a look needs nothing here: the materials are instances of it and follow it live.

**The stamp and `check`.** `build` records a hash of what went in: the program and its kit, the two bake scripts
here, the bake settings and the kiln version; and a second hash of the materials entries and the files they copy.
`check` recomputes both, and also confirms every output exists and that every file the materials and the scene name
exists. It needs neither kiln nor Blender, and `tools/check.sh` runs it (the `small` part), so CI fails on a
structure whose program, kit or settings changed without a rebuild. Changing `kit.js` therefore means rebuilding
every structure-kit structure (about four minutes each for a vault, twenty for the hall). The shared cadkit baker
(`tools/cadkit/cadkit/blender_bake_bpy.py`) is deliberately not in the stamp.

**The steps `build` runs**, for when one fails: `assemble.mjs` and kiln (the model); `bake/prep_bpy.py` (join the
parts, weld, cull buried faces, bevel a high-poly); cadkit's baker (UVs, normal, AO); `bake/edges_bpy.py` (the wide
edge mask at the structure's scale); then the materials, scene and stamp. The concrete looks
(`assets/palette/looks/concrete_*.tres`, Tristan's to tune) are listed in `docs/palette.md`; their wear shader and
texture sets are described in `tools/kiln_spike/README.md`, "The power plant".

**The first-batch programs.** Five structures (the field, trunk and hub junction vaults, the access cube with and
without its slab) are written against the earlier `tools/kiln_kit/kit.js`; their entries say `kit: kiln_kit`, and
their scenes have no socket markers (cadkit reads their `sockets.json`). They move onto this kit under #2404.

**The power plant trial.** `assets/models/facilities/power_plant/hall_kit/` is the kit-built hall
(`power_plant.kiln.js`) on the `concrete_panel` look, beside the locked `hall/`, which the game still uses.

Limits found there:

- The kit has two concrete roles, so walls, pilasters, corbels and bands all take one concrete material. The
  hand-placed hall gives them two (panel-formed walls, cast trim). A per-call finish name would restore that.
- Corner pilasters stop at the wall's corner and leave a 0.5 m notch there, which bakes almost black.
