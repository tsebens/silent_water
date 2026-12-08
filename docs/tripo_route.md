# Tripo route

How a suit (or another character-like asset) goes from concept art to a rigged, low-poly model in the game whose look comes from palette roles. Tripo, an image-to-3D service, makes the shape, the parts and the rig; local scripts in `tools/tripo_route/` make it fit the game. The first assets through it are the hard suit (`assets/models/equipment/hard_suit_tripo/`, #2272 to #2283) and the standard dive suit (#2285).

**Status: trial.** The scripts are run by hand or through `run.py`. They are not part of the asset pipeline's commands yet, and each new asset needs a person or an agent to look at the result at three points (marked **Look** below).

## What you get

- One GLB: about 25,000 to 28,000 triangles, split into Tripo's parts (16 on the hard suit), skinned to Tripo's 78-joint biped, in the game's frame (feet on Y=0, front toward +Z, a set height). One material slot, no textures inside.
- Five 2048 maps in the model's own UVs: two role masks, a normal map, ambient occlusion and an edge map.
- In Godot, a `MaskedRoleMaterial` names a palette role for each mask class and a shared `WearProfile` for wear ([`palette.md`](palette.md), "Masked roles"). The painted texture Tripo makes is used only to make the masks; it is not shipped.

## What it costs

About **$0.85 per asset** at Tripo (generation with parts 0.40, rig 0.25, texture 0.20; the rig check is free), and about 15 minutes of local baking. Tripo's files expire after about a week, so keep the downloads until the asset is done.

## Before you start

- `TRIPO_API_KEY` in the environment.
- Blender 4.5 and `uv`.
- xatlas for Blender's Python, once: `uv pip install --python-version 3.11 --target <dir> xatlas numpy`, then `export XATLAS_SITE=<dir>`.
- A work folder outside the repository (the cloud session's scratchpad, or `.asset_work/`). Nothing in it is committed.

## The steps

| # | Step | Script | Makes |
| --- | --- | --- | --- |
| 1 | Crop the views | by hand | `front.png`, `side.png`, `back.png` |
| 2 | Tripo: generate, rig, texture | `tripo.py` | `dl/parts.glb`, `dl/rigged.glb`, `dl/textured.glb` |
| | **Look:** which part is which | `parts_sheet_bpy.py` | the asset's settings file |
| 3 | Decimate, unwrap, bake normals | `decimate_bake_bpy.py` | `low.glb`, `normal.png` |
| 4 | Bake the painted texture across | `texture_bake_bpy.py` | `basecolor.png`, `low_textured.glb` |
| 5 | Split the colour into role masks | `masks.py` | `mask_a.png`, `mask_b.png`, `debug_classes.png` |
| | **Look:** are the classes right | | |
| 6 | Bake occlusion and edges | `wear_bake_bpy.py` | `ao.png`, `edges.png` |
| 7 | Install the maps, reserve a rubber patch | `resize.py`, `cap_texels.py` | the five maps in the asset's `maps/` |
| 8 | Export in the game's frame, with caps and gaiters | `export_game_bpy.py` | `game.glb` |
| 9 | Bind plates rigid, rubber soft | `rebind.py` | the asset's GLB |
| 10 | Material, scene, demo in Godot | by hand | `materials/<slug>.tres`, `<slug>.tscn` |
| | **Look:** the test motions | the demo scene | |

Steps 3 to 9 run in one go: `python tools/tripo_route/run.py tools/tripo_route/assets/<name>.json <work_dir>`. A third argument resumes from a step (`... <work_dir> 5` after changing the mask settings).

### 1. Views

Crop the concept turnaround into three images: front, side and back, each with the whole figure and nothing else (no labels, no ground line). A figure that faces image-left shows its **left** side; it goes in Tripo's `left` slot.

### 2. Tripo

`python tools/tripo_route/tripo.py front.png side.png back.png <work_dir>/dl`

It uploads the views, generates the model **with parts and without texture** (parts need texture off), rigs it as a biped, and textures it as a second task on the same model, with the same three views as the reference. The rig keeps the parts as separate skinned meshes named `tripo_part_<n>`. Replies and costs are kept in `dl/tasks.json`. The API is v3 at `https://openapi.tripo3d.ai/v3`; the calls and model versions are in the script.

### Look: which part is which

Tripo numbers the parts as it likes, and how many it makes differs by model. Run

`blender -b --factory-startup -P tools/tripo_route/parts_sheet_bpy.py -- <work_dir>/dl/rigged.glb <work_dir>/parts.png`

It draws every part in its own colour, front and back, and prints each part's height range, side and size. From that, write the asset's **settings file**, `tools/tripo_route/assets/<name>.json`:

| Key | What it says |
| --- | --- |
| `slug`, `folder` | the asset's file stem and its folder in the repository |
| `height` | the model's height in the game, in metres |
| `triangles` | the triangle target for the whole model |
| `wear_bake` | the edge bake: `radius` (model units; Tripo models are 1 unit tall), `gain`, `crease`, and AO `samples` |
| `masks` | which parts may carry the band (`band_parts`, with its hue range `band_hue`), markings, lamps and the visor; optionally `soft_below` (how dark counts as rubber, 0.30 unless set) and `soft_parts` (parts that are rubber whatever their paint, such as hoses) |
| `caps` | parts whose open edges are closed (parts that overlap others: backpack, shoulder plates) |
| `gaiters` | part to bone: limbs whose open edge on the torso gets a stretching rubber sleeve |
| `bind` | `torso` (its part number); `rigid` (part to the one bone it follows); `redirect` (for the torso: bone-name fragments whose weights are handed to another bone); `bands` (part to bone and width: a rubber-only blend on the seam with the torso); `segmented` (limb parts: plates rigid, rubber blending) |

`assets/hard_suit.json` is the worked example.

### 3. Decimate, unwrap, bake normals

Collapse-decimates each part to a share of the triangle target by its surface area, keeping skin weights. Unwraps all parts into one atlas with **xatlas**, and bakes a tangent-space normal map from the original (about 1.5 million triangles). On the hard suit xatlas gave 1,259 islands covering 49% of the sheet, against 2,512 and 20% from Blender's Smart UV Project (the script's `smart` option). Every later step reads this step's UVs, so a new unwrap means running everything after it again.

### 4. Bake the painted texture across

Emit-bakes Tripo's base colour (and metallic-roughness, unused) from its textured model onto the low-poly atlas.

### 5. Role masks

Classifies each texel of the baked colour by hue, saturation, brightness and the part it is on, into the **standard class order** ([`palette.md`](palette.md)): base (what the masks leave), soft, accent, identity, marking, glass, lamp. `mask_a` holds soft, accent, identity in red, green, blue; `mask_b` holds marking, glass, lamp. The rules: dark is soft (rubber); saturated orange is accent; the band's hue on the band parts is identity; pale and clearly brighter than the shell around it, on the marking parts, is marking; very bright on the lamp parts is lamp; the large dark regions of the visor parts are glass.

**Look** at `debug_classes.png` (grey base, black soft, orange accent, blue identity, white marking, purple glass, yellow lamp). The thresholds live in `masks.py` and were tuned on the hard suit; a suit painted differently may need its hue range in the settings or a threshold changed.

### 6. Occlusion and edges

Bakes ambient occlusion and a convex-edge map from the high-poly parts, for the wear shader. The edge mask is cadkit's (`blender_bake_bpy.py`, `emit_edges`). Radius 0.010 with gain 30 suits a suit; 0.005 with gain 12 came out too faint.

### 7. Install the maps, reserve a rubber patch

Copies the five maps into the asset's `maps/` (the normal map scaled from 4096 to 2048). Then `cap_texels.py` paints a small empty square of every map as plain dark rubber, for the faces step 8 adds, and records where it is.

In Godot the maps need **mipmaps on**, and the normal map imported **as a normal map**. Copy the `.import` settings from the hard suit's maps (`*.import` is git-ignored: add them with `git add -f`).

### 8. Export, with caps and gaiters

Turns and scales the model into the game's frame. Tripo's parts are **open shells**: cut off where they met a neighbour, with nothing underneath. Two fixes are added here, both in the rubber class:

- **Caps** close the open edges of parts that overlap others, so a plate that moves shows an underside, not a hole.
- **Gaiters**: on a limb's open edge at the torso, a second ring of vertices bound to the torso's bone. The strip between the rings has no area at rest and stretches into a rubber sleeve when the limb moves away.

On the hard suit they add about 2,600 triangles.

### 9. Bind plates rigid, rubber soft

Tripo's skin weights are smooth, so rigid plates bend like cloth. The rule here: **only the soft class flexes.**

- A `rigid` part follows one bone at weight 1.
- On a `segmented` part (a limb), every painted vertex goes wholly to the bone that moved it most (twist and share bones count as the bone they hang on); the rubber between plates blends from one plate's bone to the next.
- The torso keeps its spine and hip weights; its arm and head weights go to the chest bone.
- A `bands` part (the helmet) lets the rubber on its seam follow the torso.

Only the joint and weight data of the GLB change.

### 10. In Godot

By hand, following the hard suit's folder:

- `materials/<slug>.tres`: a `MaskedRoleMaterial` with the five maps, a role for each of the seven classes, and a `WearProfile` (`assets/materials/wear/painted_metal.tres`).
- `<slug>.tscn`: the GLB under a node that puts the material on every part (`HardSuitTripo`, which also swaps the identity role per crew slot).
- `<slug>_demo.tscn`: the demo stage and camera. Keys 1 to 4 switch the crew slot; 5 and 6 play two test motions (a walk on the spot, an arm raise); 0 returns to rest.

**Look** at the test motions for bending plates, gaps and stretched paint.

## What the second asset showed

The standard dive suit (#2285) went through with one settings file and two small script changes. What differed from the hard suit:

- **Tripo cut it into 22 parts, not 16, and not symmetrically.** One leg came as thigh, knee band and lower leg; the left arm had three small patches of its own; the hips were four parts. The parts sheet and the settings file absorbed this.
- **Which parts are rigid is a per-asset choice.** The dive suit is the lighter, more flexible suit, so its hip parts (harness, seat, crotch panel, belt) are left out of `bind.rigid` and keep Tripo's smooth weights: they stretch with the legs. A part left out of `rigid` and `segmented` keeps Tripo's weights.
- **Limbs in several parts need gaiters between them.** A gaiter can name the neighbouring part it anchors to (`"4": "R_Thigh@5"`: the lower leg's edge on the thigh).
- **A suit painted dark all over has no clean line between shell and rubber.** With the hard suit's threshold 42% of the surface came out as rubber. `soft_below` 0.18 brought that to 12%, at the cost of the black gloves, boots and knee backs reading as shell. The visor then needed its own darkness rule.
- **The helmet's number was taken for a lamp**, and the forearm bands of the concept did not come through.

## Known limits

- **Raised arms look rough.** At a full sideways raise the shoulder plate lifts and the gaiter stretches far. Keep arms below the shoulder in animation, or expect to rework the shoulder.
- **No game animation has been played on the rig.** The test motions are built in code. The skeleton is Tripo's, not the crew skeleton ([`crew_skeleton.md`](crew_skeleton.md)); retargeting is untested.
- **The unwrap is automatic.** About 1,250 islands, rotated freely, seams not hidden. Good enough for baked maps; not for tiling role textures or hand-painted fixes.
- **The classifier is tuned by eye.** Markings are caught in part, and a few plate-edge highlights are taken for markings.
- **The torso is not split into plates.** It keeps Tripo's smooth spine weights.
- **Where no rubber parts two bones' plates, they meet in a hard seam.**
- **Interior lighting only.** The masked shader has no water absorption yet.
- Role choices in the materials are stand-ins; the look is Tristan's ([`asset_process.md`](asset_process.md), 6.8).
