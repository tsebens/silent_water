# Tripo route scripts

Concept views to a rigged, parted, low-poly model whose look comes from palette roles. The workflow, step by step,
is in [`docs/tripo_route.md`](../../docs/tripo_route.md). Read it first.

| Script | Step |
| --- | --- |
| `tripo.py` | 2: upload, generate with parts, rig, texture, download |
| `parts_sheet_bpy.py` | which part is which, for writing the settings file |
| `run.py` | steps 3 to 9 in one go, from a settings file |
| `decimate_bake_bpy.py` | 3: decimate, xatlas unwrap, normal bake |
| `texture_bake_bpy.py` | 4: bake Tripo's painted texture onto the atlas |
| `masks.py` | 5: split the colour into role masks |
| `wear_bake_bpy.py` | 6: occlusion and edge maps |
| `resize.py`, `cap_texels.py` | 7: install the maps, paint the rubber patch |
| `export_game_bpy.py` | 8: game frame, caps, gaiters |
| `rebind.py` | 9: plates rigid, rubber soft |
| `assets/<name>.json` | one settings file per asset |
