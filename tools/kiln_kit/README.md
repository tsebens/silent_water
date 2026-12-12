# Structure dressing kit (#2377)

Helper calls ("endpoints") for building structure models in [kiln](https://github.com/instruktlabs/kiln) quickly and
alike, and the scripts that turn a kiln model into a baked game asset by the power plant's route (#2373,
`tools/kiln_spike/README.md`).

| File | What it is |
| --- | --- |
| `kit.js` | The endpoints. A kiln program has nothing to import, so `build.py` puts this file in front of it. |
| `structures/<name>.kiln.js` | One structure's program: it calls `structureKit(root)` and builds with what that returns. |
| `build.py` | Runs kiln on kit + program; writes the GLB, its sockets and a report (bounds, triangles by role). |
| `bake.py` | Prep, bake and edge mask in Blender; writes the asset folder (mesh, maps, concrete materials, scene). |

## Endpoints

All in the game's site frame (metres, x east, y up from the seabed, front toward -z). A wall is named by the way it
faces (`south` is the front); a position along a wall is the site coordinate that runs along it, so numbers come
straight from a site program.

| Endpoint | Makes |
| --- | --- |
| `mass(name, {x, y, z}, {chamfer})` | A structure's body: a box, optionally with two top edges cut at 45 degrees. |
| `face(mass, side)` | A wall's frame: `at(u, y, out)` for a point, `slab(...)` for a box on the wall. |
| `ribs(face, {at, w, proud, y, foot})` | Vertical ribs on a wall, with optional flared feet. |
| `ribsAround(mass, {across, at, w, proud, y0})` | Portal ribs up one wall, over the roof and down the other. |
| `roofSlab(mass, {overhang, t, fascia})` | An overhanging roof slab with an optional fascia band. |
| `opening(face, {name, kind, u, y, w, h, frame, hood})` | A framed opening for a part the game places; records a socket. |
| `lightStrip(face, {name, u, y, w, h, out})` | A lamp bar on a wall. |
| `hazard(face, {name, u, y})` | A hazard-striped plate on a wall. |
| `socket(name, kind, at, normal, size)` | A socket on its own (a gland, a mast). |

Rules every endpoint keeps: a material is named by its palette role; part names are stable; sockets go to
`<name>.sockets.json`; triangles are reported by role.

`roofSlab` is not yet used by a structure.

## Running it

Kiln is not committed: `npm install --prefix /tmp/kiln @instruktlabs/kiln` (or set `KILN_DIR`). Blender 4.5 and
Pillow are needed for the bake.

```bash
python3 tools/kiln_kit/build.py field_junction <work> --views
python3 tools/kiln_kit/bake.py field_junction <work> assets/models/facilities/field_junction/vault field_junction_vault
godot --headless --path . --import
xvfb-run -a godot --path . --rendering-driver vulkan res://tests/scene_shot.tscn -- \
    res://assets/models/facilities/field_junction/vault/field_junction_vault.tscn <shots> \
    assets/models/facilities/field_junction/vault/cameras.json --seabed
```

## Structures

- **Field junction** (#2394): `structures/field_junction.kiln.js`, baked to
  `assets/models/facilities/field_junction/vault/`; the generated `field_junction.tscn` instances it as `Exterior`.
- **Trunk junction** (#2397): `structures/trunk_junction.kiln.js`, baked to
  `assets/models/facilities/trunk_junction/vault/` (`--bevel 0.035 --edge 0.15`); the generated `trunk_junction.tscn`
  instances it as `Exterior/Building`, beside `Exterior/Site` (the hatch, cube plinth, link and work light).
- **Access cube** (#2403): `structures/access_cube.kiln.js` (the cube, its lock and the docking saddle, no slab),
  baked to `assets/models/facilities/dry_cube/shell/`, and `structures/access_cube_slab.kiln.js` (the same on its
  0.5 m slab), baked to `assets/models/facilities/dry_cube/shell_slab/`. Both are baked with `--metal-wear`. The
  generated `dry_cube.tscn` (`tools/cadkit/scenes/dry_cube.py`) instances the first as `Exterior` and places the
  docking collar and the capsule wall hatch on its `dock` and `diver_lock` sockets; no site uses the slab one yet.

## A structure built from another

A program whose first line is `// kit:extends <base>` gets the base's program in front of it, with the base's
`build` renamed `build_<base>` (and `meta`, `meta_<base>`). It calls the base's build, which may take options, and
adds to the root it returns: `access_cube_slab` calls `build_access_cube({ lift: 0.5 })` and adds the slab.

## Worn steel

`bake.py --metal-wear` writes `materials/steel_worn.tres`, a `MaterialInstance` of the `painted_steel` look
(`wear_blend.gdshader`) on the asset's baked maps, and puts it on the `infra_metal` and `infra_metal_light` surfaces.
Without the flag those surfaces keep their palette role materials.

After changing a structure's program, run `build.py` and `bake.py` again, then `cadkit build <slug>`: cadkit checks
that the baked vault's bounds stay within 0.25 m of the program's massing.
