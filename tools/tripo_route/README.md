# Tripo route (trial)

Scripts from the Tripo trial (#2272, #2276): concept views to a rigged, parted, low-poly model whose colours come
from palette roles. They were run by hand, once, on the hard suit; this is a record of the route, not a pipeline
command yet. The result is `assets/models/equipment/hard_suit_tripo/`.

## Steps

1. **Views.** Crop the concept turnaround into front, side and back images. A figure facing image-left shows its
   left side: it goes in Tripo's `left` slot.
2. **Tripo** (v3 API, `https://openapi.tripo3d.ai/v3`, key in `TRIPO_API_KEY`; poll `GET /tasks/{id}`):
   - `POST /files` for each image (multipart `file`), giving a `file_token`.
   - `POST /generation/multiview-to-model` with `model: v3.1-20260211`, `inputs: [{front}, {left}, {back}]`,
     `generate_parts: true`, `texture: false`, `pbr: false`. Parts need texture off. Result: one GLB, nodes
     `tripo_part_<n>`, about 1.5M triangles.
   - `POST /animations/rig-check`, then `POST /animations/rig` (`model: v3.0-20260909`, `rig_type: biped`) on that
     task id. The rig keeps the parts as separate skinned meshes.
   - `POST /models/texture` on the generation task id with `texture_prompt.images` (the same three views),
     `texture_quality: detailed`, `pbr: true`. Result: the parts model with a base colour, normal and
     metallic-roughness map per part.
   - Outputs download from `openapi-dl.data.tripo3d.com` and expire after about a week.
3. **Decimate, unwrap and bake normals** (Blender 4.5, headless):
   `XATLAS_SITE=<dir> blender -b --factory-startup -P decimate_bake_bpy.py -- rigged.glb <out_dir> 25000 4096 xatlas`.
   Collapse-decimates each part to a share of the triangle target by surface area (skin weights kept), unwraps all
   parts into one atlas and bakes a tangent-space normal map from the original. The unwrap is **xatlas** (#2280),
   which needs the `xatlas` and `numpy` packages for Blender's Python in `<dir>`:
   `uv pip install --python-version 3.11 --target <dir> xatlas numpy`. The last argument `smart` gives Blender's
   Smart UV Project instead, the first trial's unwrap. On the suit: 1,259 islands covering 49% of the sheet with
   xatlas, against 2,512 islands and 20% with Smart UV. Every later step reads the UVs from this step's GLB, so a
   new unwrap means running steps 4 to 7 again.
4. **Bake the painted textures across**:
   `blender -b --factory-startup -P texture_bake_bpy.py -- textured.glb <out_dir>/hard_suit_rigged_25k.glb <out_dir> 4096`.
   Emit-bakes base colour and metallic-roughness from Tripo's textured model onto the low-poly atlas.
5. **Split the colour into role masks**:
   `uv run --no-project --with numpy --with pillow --with scipy python masks.py <low>.glb <basecolor>.png <out_dir> 2048`.
   Classifies each texel by hue, brightness and the part it is on, and writes `mask_a.png` (rubber, orange, band)
   and `mask_b.png` (marking, visor, lamp); the shell is what the masks leave. This is the **standard class order**
   (`docs/palette.md`, "Masked roles": base, soft, accent, identity, marking, glass, lamp); every masked model keeps
   it, with a channel left empty for a class it lacks. The thresholds and part numbers in
   the script are the hard suit's.
6. **Bake occlusion and edges** for wear:
   `blender -b --factory-startup -P wear_bake_bpy.py -- <high>.glb <low>.glb <out_dir> 2048 0.010 30 3 32`
   (edge radius in model units, edge gain, crease power, AO samples; the model is 1 unit tall here). Writes an
   ambient-occlusion map and a convex-edge map in the low-poly atlas. The edge mask is cadkit's
   (`blender_bake_bpy.py`, `emit_edges`). A smaller radius or gain (0.005, 12) came out too faint.
7. **Reserve a rubber patch in the atlas** for the faces step 8 adds (#2283):
   `uv run --no-project --with numpy --with pillow --with scipy python cap_texels.py <low>.glb <mask_a> <mask_b> <normal> <ao> <edges>`.
   Paints a small empty square of every map as plain dark rubber and prints `CAP_UV <u> <v> <half>`.
8. **Export in the game's frame, with caps and gaiters**:
   `blender -b --factory-startup -P export_game_bpy.py -- <low_textured>.glb hard_suit_tripo.glb 2.1 6,7,10,11 <u> <v> <half> 3:Spine02,4:Spine02,1:Pelvis,2:Pelvis`
   (feet on Y=0, front toward +Z, 2.1 m tall, no textures). Tripo's parts are open shells. **Caps** close the open
   edges of the overlapping parts (backpack, shoulder plates). A **gaiter** is a second ring of vertices on a limb's
   open edge, bound to the torso's bone: the strip between the rings has no area at rest and stretches into a rubber
   sleeve when the limb moves away. About 2,600 triangles in all.
9. **Bind plates rigid, rubber soft** (#2282, #2283):
   `uv run --no-project --with numpy --with pillow python rebind.py hard_suit_tripo.glb hard_suit_tripo.glb <mask_a>`.
   Tripo's skin weights are smooth, so plates bend with the limbs. Flex is kept to one class, the rubber: on the legs
   and arms every painted vertex goes wholly to the bone that moved it most, and the rubber between plates blends
   from one plate's bone to the next. The helmet goes to `Head`, the backpack and nozzles to `Spine02`, each shoulder
   plate to its `Upperarm`; the torso's arm and head weights go to `Spine02`. Run it once, on the exported GLB.
10. **In Godot**, a `MaskedRoleMaterial` (`docs/palette.md`, "Masked roles") names a role for each class and takes
   the two masks, the normal map and, for wear, the occlusion and edge maps. Import the maps with mipmaps on, the
   normal map as a normal map.

## Known rough edges

- The xatlas atlas still has about 1,250 charts: the decimated surface is too bumpy to flatten in large pieces, and
  xatlas's chart settings barely change the count. Charts are not aligned or placed with seams hidden; that needs
  seams marked by hand.
- Parts are open meshes where they meet their neighbours.
- The marking mask catches the chest number but only part of the shoulder numbers, and a few plate-edge highlights.
- The scripts' render steps are review aids and can be removed.
