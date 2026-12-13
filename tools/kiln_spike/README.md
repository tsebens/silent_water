# Kiln spike: hard suit

An exploratory test of [kiln](https://github.com/instruktlabs/kiln) (`@instruktlabs/kiln`, MIT) as a route for
building assets from concept art. The subject is the hard suit
(`assets/models/concepts/equipment/hard_suit/concept/hard_suit_turnaround.png`). Nothing here is wired into the game
or the asset pipeline.

## What it does

A kiln program is JavaScript that builds a model from primitives. `hard_suit.template.js` is the suit with every key
dimension (about 75) in one block `P`; `gen_suit.py` fills that block from a fit file and writes `hard_suit.kiln.js`.
The dimensions are found by an optimiser, not by hand, against two references:

- **The art's outlines.** `art_masks.py` segments the three turnaround views; `suit_params.py` draws the same
  primitives as flat silhouettes, fast enough to fit against.
- **The Tripo model's volume.** The Tripo suit (PR #2286, `hard_suit_tripo.glb`) came down in 16 parts.
  `tripo_align.py` scales it to the art, `tripo_solid.py` fills the assembled suit with 1 cm voxels and gives every
  inside voxel to the nearest part, and `suit_vox.py` scores kiln volume against those territories, so the score does
  not depend on how either model is cut into parts.

`fit_combined.py` fits everything to both at once (under five minutes). `fit_suit.py` is the outline-only fit and
`fit_vox.py` a volume-only fit of chosen part groups. The fits run on fast stand-ins for the kiln geometry; every
reported number is then measured on the baked kiln model (`bake.sh`: `vox_score.py` for volume, `measure.py` for
outlines).

## Results (baked model)

| Volume shared with Tripo | Outline-only fit | Combined fit |
|---|---|---|
| Torso | 0.804 | 0.869 |
| Legs | 0.678 | 0.870 |
| Arms | 0.704 | 0.885 |
| Helmet | 0.875 | 0.896 |
| Pack | 0.822 | 0.871 |
| Pauldrons | 0.718 | 0.934 |
| Hands | 0.357 | 0.647 |
| Nozzles | 0.553 | 0.575 |
| Whole suit | 0.749 | 0.872 |

| Outline shared with art | Hand-placed (v3) | Outline-only fit | Combined fit |
|---|---|---|---|
| Front | 0.886 | 0.877 | 0.948 |
| Side | 0.804 | 0.937 | 0.937 |
| Back | 0.887 | 0.880 | 0.950 |

`results/` holds the fit files, the part scores and comparison sheets.

## Shaped parts: pauldron, glove, nozzle

The territory score flatters a part whose neighbours fill the same space, so these three are scored part against part:
the kiln part's own volume against the Tripo part's (`shaped.py score`), with the mean distance between the two
surfaces as a second number. `shaped.py` holds each part's dimensions and a fast voxel model, and fits each directly
to its Tripo part. The kiln geometry uses kiln's solid operations (`boolDiff`, `hull`).

| Part | Before: shared volume, surface gap | Shaped: shared volume, surface gap | How it is built |
|---|---|---|---|
| Pauldron | 0.080, 41.6 mm | 0.782, 6.5 mm | An ellipsoid dome, hollowed by a second ellipsoid on the arm side, trimmed along its lower edge |
| Glove | 0.398, 17.1 mm | 0.777, 5.3 mm | A convex skin over the wrist, four knuckles and the thumb base, plus two-segment fingers and thumb |
| Nozzle | 0.289, 20.8 mm | 0.808, 2.2 mm | A solid neck and a hollow bell |

The whole-suit numbers barely move (0.872 to 0.873 shared volume, 0.945 art outline): these parts are small.
Adding three flat facets to the pauldron did not help (0.782 to 0.787) and was dropped. The Tripo nozzles are about
two-thirds the width of the ones drawn in the art's back view; the kiln nozzles follow Tripo.

## Helmet shrink-wrap trial

`wrap_part.py` (Blender) casts rays out from the kiln helmet's centre and moves the vertices of a sphere onto the
Tripo helmet's outermost surface, at three resolutions and three amounts of smoothing. `wrap_embed.py` splits the
result into shell and visor and writes it as data; `gen_suit.py --helmet-wrap <json>` puts it in the kiln program,
which builds it with `meshGeo`. Without that flag the helmet is built from primitives, as committed.

| Helmet, part against part | Triangles | Shared volume | Surface gap |
|---|---|---|---|
| Kiln primitives | 8,212 | 0.741 | 21.8 mm |
| Wrapped shell, 320 | 320 | 0.927 | 5.3 mm |
| Wrapped shell, 1,280 | 1,280 | 0.972 | 2.0 mm |
| Wrapped shell, 5,120 | 5,120 | 0.988 | 0.8 mm |
| Hybrid: smoothed 1,280 wrap, primitive pods and light bar | 6,068 | 0.905 | 7.1 mm |

The wrap wins every number and looks worse than the primitives (`results/helmet_closeups.jpg`). It records where the
surface is, not where its edges are: evenly spread triangles and smooth shading turn pods, crest and visor frame into
soft lumps, at any resolution tried. The hybrid reads cleanly but has lost the crest and visor frame, which were not
rebuilt as primitives. Kiln's `meshGeo` rejects vertices that no face uses, so each sub-mesh carries its own.

## Lessons

- An outline score needs a visual check every round. The first outline fit buried the visor and hid the nozzles while
  scoring well.
- Three flat views do not fix depth. The outline-only fit made the legs 162 L against Tripo's 137 L.
- Check the reference before trusting a disagreement. The first art masks had the gap between the legs filled in
  (the ground line closes it off), which merged the model's legs and looked like a conflict between the art and Tripo.
- Most Tripo parts are open shells. Capping each part's holes carves false hollows; filling the assembled suit works.
- Ellipsoids, cylinders and boxes top out near 0.87 to 0.93 per part on the territory score. Hands and nozzles need shaped geometry.
- Volume and surface-gap scores do not see edges. The wrapped helmet scored 0.99 and reads as melted.
- A part can score well by territory and still be the wrong shape. The box pauldron scored 0.93 by territory and 0.08 part against part.

## Running it

Kiln and its outputs are not committed. In this folder:

```bash
npm install --prefix /tmp/kiln @instruktlabs/kiln
```

then create a kiln workspace so `kiln.mjs` sits beside these files (see kiln's README), and put the Tripo GLB's
dumped parts at `out/tripo_parts.npz` (`blender -b -P dump_glb.py -- <glb> out/tripo_parts.npz`). Python steps that
need scipy run under the cadkit environment (`uv run --project ../cadkit python <script>`). Order: `art_masks.py`,
`tripo_align.py`, `tripo_solid.py`, a fit, then `source bake.sh; bake results/fit_combined.json <tag> results/fit_shaped_parts.json`.
`part_views.py` renders clay close-ups of chosen parts of a GLB.

In the cloud container kiln's GPU renderer refuses the software adapter, so kiln's own views are flat-coloured;
`blender_glb.py` renders shaded views of the GLB.

`hard_suit_v1.kiln.js` and `hard_suit_v3.kiln.js` are the first hand-placed passes, kept for comparison.

## Second subject: the power plant (#2364)

`power_plant.kiln.js` builds the power plant against its locked concept
(`assets/models/concepts/infrastructure/power_plant/concept/power_plant_three_quarter.png`, v6), hand-placed from the
greybox program (`assets/models/facilities/power_plant/program.yaml`, draft 2): the hall and its pilasters, the roof
slab and corbels, the fluted containment drum and stepped dome, the braced stack, the intake and outfall, the annex with
its glands and hub cables, the front hatches, readout and mast, and the access cube with the docked sub for context.
About 7,200 triangles, two passes, no fitting. Site (x, y, z) sits at kiln (x, y, -z); the seabed patch is for the
comparison shot only.

```
node kiln.mjs render tools/kiln_spike/power_plant.kiln.js --out out/power_plant.glb --json
blender -b --factory-startup --python-exit-code 1 -P tools/kiln_spike/plant_views.py -- out/power_plant.glb out/shaded
```

`plant_views.py` renders the GLB from the program's `three_quarter`, `approach` and `back` cameras (Blender's frame is
the blockout's), so the three-quarter view compares directly with v6.

### The plant's model (#2364, #2373)

The hall alone, baked and dressed in generated concrete, in `assets/models/facilities/power_plant/hall/` (scene
`power_plant_hall.tscn`, renders in `review/`). Tristan locked it in as the game's power plant (2026-12-10): the
generated `power_plant.tscn` (`tools/cadkit/scenes/power_plant.py`) instances it as `Exterior/Building`, beside the
game parts it places itself (the stack's `Lamp` band, the hub glands, the marker mast, the readout housing, the
dry cube and its plinth, work light and `cube_link` conduit), so the kiln program leaves those out. cadkit checks that
the baked building's bounds match the program's massing solids (`HALL_FIT`, 0.4 m); those solids also give the
collision boxes. After changing the kiln program, run every step below again, then `cadkit build power_plant`. The route:

1. **Concrete sets.** `plant/concrete_gen.py` writes tileable sets to `assets/palette/textures/concrete_*`: steel-panel
   formed (4.8 m tile: 2.4 x 1.2 m panels, joint fins, plugged tie cones), cast, board-marked, pitted (weathered face),
   worn aggregate, spalled (lighter fracture) and a silt overlay; each has basecolor, normal (OpenGL), roughness and
   height, from periodic spectral noise and toroidal Worley cells. `python3 tools/kiln_spike/plant/concrete_gen.py`.
2. **Prep.** `tools/structure_kit/bake/prep_bpy.py` joins the kiln parts into one mesh, culls faces buried in other parts or under the
   seabed (about a fifth of them), and writes a high-poly with every part's edges bevelled (6 cm):
   `blender -b --factory-startup --python-exit-code 1 -P tools/structure_kit/bake/prep_bpy.py -- out/hall.glb <work> power_plant_hall 0.06`
3. **Bake.** cadkit's baker gives UVs, normal, AO and a 6 cm edge mask:
   `blender -b --factory-startup --python-exit-code 1 -P tools/cadkit/cadkit/blender_bake_bpy.py -- <work>/power_plant_hall_hi.glb <maps> --low <work>/power_plant_hall.glb --size 4096 --edge-radius 0.06 --cage 0.03 --ray 0.15 --smooth-angle 30 --hi-smooth-angle 30`
   (`--hi-smooth-angle 30` keeps the high-poly's faces flat; smoothing it whole bent every big face's normal.)
   Then `tools/structure_kit/bake/edges_bpy.py` bakes the edge mask again at a building's radius (30 cm, low gain) onto the same
   UVs; that wide mask is the scene's `edges` map.
4. **Shader.** `assets/materials/shaders/concrete_wear.gdshader` layers base (steel panel or cast), weathered (pitted,
   in broad patches over the faces), broken (spalled, on the arrises) and silt (up-facing and low-AO places): faces
   pit and roughen, edges crack, spall and turn lighter (Tristan's review).
   The layers are broken up by object-space noise and blended by each set's
   height; the sets are object-space triplanar so board marks run level. `SurfaceMaterialMap`
   (`src/lab/surface_material_map.gd`) puts the materials on the GLB's surfaces by name. The tuned parameters live in
   the looks `assets/palette/looks/concrete_cast.tres`, `concrete_cast_dark.tres` and `concrete_panel.tres`; the hall's
   three materials are `MaterialInstance`s of them that add only the hall's maps (`docs/palette.md`).
5. **Renders.** `xvfb-run -a godot --path . --rendering-driver vulkan res://tests/scene_shot.tscn -- res://assets/models/facilities/power_plant/hall/power_plant_hall.tscn <out> assets/models/facilities/power_plant/hall/cameras.json --seabed`

**Frame:** the kiln program builds in the game's site frame (x east, y up, front toward -z), point for point. The
blockout the concept art was painted over was in (x, y, -z), a mirror of it, so from the same camera the model is the
mirror image of concept v6 (from the three-quarter view the cube is on the left and the intake on the right, the other
way round from the painting). The trial built the mirrored frame;
the locked model follows the program.
