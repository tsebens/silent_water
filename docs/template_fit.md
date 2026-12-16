# Template fit: from an image-to-3D mesh to scripted parts

An experimental route (#2262) for turning concept art into a game-ready asset when the shape is too free for a
brief-and-greybox build. An image-to-3D model makes a rough mesh from the art. That mesh is never shipped. It is a
**template**: something to measure scripted parts against until they match it.

The tools are in `tools/template_fit/`, one script per step, each run with `uv run <script>.py` and each documented
in its own docstring. Work files go in a git-ignored folder under `.asset_work/`. So far the route has been used
once, on the scout sub's exterior (`assets/models/vehicles/scout_template/`).

## The rule

**The source mesh helps find parts. Nothing from it reaches the final asset.**

- Its shape, colour and surface relief are evidence: they say where a part is, how big it is, and where one part
  ends and the next begins.
- Its texture and normals are not usable as a finish. They carry baked-in shading, smeared edges and the images of
  neighbouring parts, and they do not map cleanly onto clean geometry. We tried carrying them across, as baked maps
  and as redrawn paint, and dropped both.
- The final asset is an independent set of scripted parts. Every solid names a known finish, and that finish alone
  decides how it looks.

## The steps

Frame throughout: the scout's (bow -Z, +X starboard, Y up, metres).

### 0. Get the mesh

One image goes to an image-to-3D model. So far that is TRELLIS.2 on fal.ai, through the asset pipeline's adapter
(`tools/asset_pipeline/asset_pipeline/adapters/fal_trellis.py`, or `asset to3d --3d-provider trellis`), at about
$0.30 a run. It reads the key from `FAL_KEY`: in the git-ignored `tools/asset_pipeline/.env` locally, and as an
environment variable of that name in the cloud environment. (A cloud session started before the variable was
renamed has it as `FAL_API_KEY` and must pass it through: `FAL_KEY="$FAL_API_KEY" uv run ...`.)

#### Colour-coded art

Before the image goes to the 3D model, it can be repainted as a parts diagram: the same pose and shapes, every
part we want one saturated colour, and all stripes, straps, numbers and bands removed. The 3D model carries those
colours all the way round the mesh, including the sides the image never showed, so the mesh arrives with the parts
list painted on it. `colour_split.py` (step 2) then cuts the template along the colours.

- Repaint on Nano Banana 2.1 from the image that would have gone to the 3D model. The prompt lists each part and
  its colour, and says what belongs to it ("torso, from collar to belt, including the chest plate and shoulders").
  The dive suit's prompt is in `tools/template_fit/parts/dive_suit/colour_prompt.txt`.
- Choose colours far apart in hue. Two that come back alike (the suit's hands and backpack both came back violet)
  can still be told apart by where they are, but distinct colours are simpler.
- The repaint redraws the subject a little: proportions hold, surface detail is simplified. That suits a template.
  The original art stays the reference for what each part looks like.
- A part the prompt does not name is absorbed by a neighbour (the suit's hips went to the torso).

### 1. Make the template

`template_fit.py template <raw.glb> <template_dir>` aligns the raw mesh to the frame, fills it solid and mirrors the
side the art shows, so the template is symmetric. `template_fit.py score` compares any candidate model with it, as
filled solids and as outer skins; `template_fit.py sheet` renders eight views of any GLB.

### 2. Find the parts

Three kinds of evidence, each for what the others cannot see:

| Evidence | Tool | Finds |
|---|---|---|
| Volume | `decompose.py` | The big lumps: fits one simple shape to the template, subtracts it, and repeats on what is left. |
| Colour | `regions.py`, `materials.py` | Boundaries the shape does not show (where glass ends and hull begins), and which finish each solid has in the art. |
| Painted parts | `colour_split.py` | Everything, when the art was colour-coded (above): one target per named part, cut along the colours. |
| Joints | `segment_figure.py` | For a standing figure without colour coding: cuts at the joints, one segment per bone. Rougher than painted parts. |
| Relief | `relief.py` | Wide, shallow things the volume step folds into the solid under them (a collar, a frame, a raised strip). |

### 3. Script each part and fit it

A part is a short script in `tools/template_fit/parts/`: `PARAMS` (first guess, bounds, snap step) and
`build(params)`, which returns named build123d solids. Which fitter tunes it depends on how the part was found:

- `fit_part.py`: a part found by volume, tuned against its lump of the template, then snapped to round numbers.
- `region_part.py`: a part found by colour (the dome), built at its script's numbers and checked against its region.
- `fit_feature.py`: a feature found by relief (the pod collar), a height profile laid on its host solid.

A part script also says how the part joins the rest: `MIRROR` (a port copy), `CUTS` (solids it is cut out of),
`HOST` (the solid a feature sits on), and `MATERIALS` (step 5).

### 4. Build the model

`build_model.py <work_dir> <out_dir>` rebuilds every part from its script and tuned numbers, tessellates each solid
to a triangle budget, applies the cuts, and writes one GLB per part, the whole model, and `model.json`.

### 5. Name the finishes

Each solid names its finish in its part script: `MATERIALS = {"Nozzle": "dark"}`. A solid that names nothing gets
the default. The finishes are listed in `tools/template_fit/finishes.json`: a colour over a pre-made surface, worn
through to a second surface on exposed edges; or glass. The pre-made surfaces are CC0 downloads
(`material_library.json`, `fetch_materials.py`); the ones in use are committed with the palette's shared textures,
`assets/palette/textures/<surface>/` (`satin_coat`, `matte_coat`, `polished_steel`), each with its `source.json`.

`materials.py` reports what finish the art shows on each solid. That is a suggestion to read, not an input: the
part script is the only authority.

### 6. Bake the wear maps

`bake_parts.py <model_dir> <out_dir>` unwraps each part (its solids share one layout) and bakes two maps from the
part's own geometry in Blender: ambient occlusion with every part in place, and a soft convex-edge mask. Nothing is
baked from the source mesh.

### 7. Export to Godot

`godot_export.py <work_dir> <asset_dir>` writes the mesh, one wear map per part, one material per part and finish,
and a scene that assigns them. The materials use `assets/palette/shaders/edge_wear_paint.gdshader`: the finish's
coat, worn to bare metal where the edge mask passes a noisy threshold and occlusion does not protect it.

Glass is the exception: a solid with the `glass` finish takes the palette's `glass` role
(`assets/palette/roles/glass.tres`) and gets no material file of its own.

### 8. Hollow it (a model people go inside)

The parts are solid lumps, so the exported model is a solid shell. `interior.py <asset_dir>` turns it into a hull
with a cabin. It reads the solid model from `<asset_dir>/source/<name>_solid.glb` (the exporter puts a copy there
when the folder has an `interior.json`) and the folder's `interior.json`, and writes:

- `<name>.glb` again, with two meshes replaced: the hull loses the wall behind the dome, and the dome's glass
  becomes a shell with an outer and an inner face.
- `<name>_interior.glb` and `<name>_interior.tscn`: the lining (the hull's inside face, one wall thickness in),
  one slab per bulkhead cut to the hull's section where it stands, one per deck cut to the hull's plan, the ladder
  shaft's port and starboard walls, a `capsule_wall_hatch` from the asset library in every hatch opening, and the
  library's `ladder` in the shaft, from the lowest deck to the roof. `<name>.tscn` instances it as `Interior`.
- `maps/interior_<group>_ao.png` and `_edges.png`, and `materials/interior_<group>__worn.tres`: the interior's
  wear maps and materials. The meshes are unwrapped and baked in Blender by `bake_parts_bpy.py` (the same baker as
  step 6, so `blender` must be on `PATH`; it takes about seven minutes), in two groups that each share a layout:
  `interior_lining` (lining and dome seal) and `interior_structure` (bulkheads, decks, shaft walls). Each material is
  a `MaterialInstance` of the `painted_steel` look ([`palette.md`](palette.md)) with the group's two maps and a `tile`
  that puts the look's surface textures at three repeats a metre.

`interior.json` holds what a person tunes: a uniform scale for the whole model (the scout is at 1.15, so two decks
with standing headroom fit), the solids that count as hull, the wall thickness, the deck levels, each
bulkhead's station and hatches, the decks, and the ladder shaft (between two bulkheads, with no deck but
the lowest: its hatches are worked from the ladder; `shape` is `flat_wall`, a rectangle with the ladder on a flat
wall and the hatches on the climber's line, or `capsule`, with round ends and the hatches beside that line). Its `about` explains every field. `--sections` prints the cabin's width at each height and station, and the standing
room along the centreline: the tables to read before moving a deck or a bulkhead, or changing the scale.

The cabin is found from a distance field, not from the part scripts: the hull and the dome are joined into one
solid, and the cabin is everything deeper inside it than the wall thickness. Where another part reaches in through
the hull (a blister, the arm cradle), the lining bends around it.

Check the result with `tests/material_stills.tscn`, which renders a scene from five sun angles (and, with `--mask`,
the wear mask alone). `wear_test_block.py` makes a small block with every finish for trying shader changes quickly.

## The other route: ship the source mesh

For a figure that only has to look right and bend (a suit, not a sub with hatches), the scripted parts are not
needed. `skin_source.py <template_dir> <label_points.npz | none> <rig.json> <out_dir>` takes the source mesh as it
is and:

1. reduces it to about 20,000 triangles (`--tris`) and gives it new UVs;
2. bakes colour, normal, roughness and metallic maps from the full mesh (`--map`, 2048 by default);
3. binds it to the crew skeleton ([`crew_skeleton.md`](crew_skeleton.md)) from the joints in `rig.json`;
4. renders stress poses front and back, each stood on the floor, and writes `suit_rigged.glb` and `suit.blend`.

There are two ways to bind, chosen by the second argument:

- **By labels** (the dive suit, `parts/dive_suit/rig.json`): each vertex takes the part of the nearest point on the
  colour-coded twin, and each part belongs to a bone. This needs the coded mesh to match the painted one in pose
  and proportion.
- **By hand** (`none`; the hard suit, `parts/hard_suit/rig.json`): each vertex follows the bone whose capsule it is
  nearest to, counting distance in radii; a box gives everything inside it to one bone.

What we learned:

- **Generate the mesh in an A-pose.** With the arms hanging, the mesh welds them to the body and no binding is
  clean (`cut_welds` in a rig is the partial remedy). A three-quarter front view with the arms about 45 degrees
  out gave a mesh that binds by hand with no cutting (`parts/hard_suit/a_pose_prompt.txt`). A profile view cannot
  show that pose.
- **A coded twin from a second generation may not match.** The hard suit's coded mesh came back with a floor slab
  and different proportions, so it was not used.
- **Put the joints at the wearer's joints**, not at the folds of the suit.
- A rig whose rest pose is not arms-down names its own stress poses under `poses`.

`walk_test_bpy.py` renders a walk cycle from the `suit.blend`, as a quick check of the rig in motion. Neither suit
is imported into Godot yet.

## What is not settled

- **Where this sits beside cadkit.** These parts are build123d scripts like cadkit's, but they are not cadkit
  scenes: no `component.yaml`, no palette roles, no entry in `cadkit catalogue`. The finishes here are a stand-in
  for palette roles ([`palette.md`](palette.md)), and the look is Tristan's to own
  ([`asset_process.md`](asset_process.md), 6.8). Folding the route into cadkit is undecided.
- **Painted detail** (stripes, rings, panels) is designed and scripted by us, later. It is not recovered from the art.
- **Hull plates.** The scout's hull is one solid; the art shows several plates (#2263).
- **Parts that poke through each other** are not detected by any step (#2264).
- **Interiors.** The template is filled solid, so the route only covers what the art shows from outside.
