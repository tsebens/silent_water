# Structure dressing kit (#2377)

Helper calls ("endpoints") for building structure models in [kiln](https://github.com/instruktlabs/kiln) quickly and
alike. This is the first batch, kept until its four structures move onto `tools/structure_kit/` (#2404). They are
built and baked by `tools/structure_kit/structure.py` (its README, "From program to game asset"), from their entries
in `tools/structure_kit/structures.yaml` (`kit: kiln_kit`).

| File | What it is |
| --- | --- |
| `kit.js` | The endpoints. A kiln program has nothing to import, so `structure.py` puts this file in front of it. |
| `structures/<name>.kiln.js` | One structure's program: it calls `structureKit(root)` and builds with what that returns. |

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

```bash
python3 tools/structure_kit/structure.py model field_junction_vault --views
python3 tools/structure_kit/structure.py build field_junction_vault
godot --headless --path . --import
python3 tools/structure_kit/structure.py review field_junction_vault
```

## Structures

- **Field junction** (#2394): `structures/field_junction.kiln.js`, baked to
  `assets/models/facilities/field_junction/vault/`; the generated `field_junction.tscn` instances it as `Exterior`.
- **Trunk junction** (#2397): `structures/trunk_junction.kiln.js`, baked to
  `assets/models/facilities/trunk_junction/vault/` (bevel 0.035 m, edge 0.15 m in the manifest); the generated `trunk_junction.tscn`
  instances it as `Exterior/Building`, beside `Exterior/Site` (the hatch); the access cube stands on its roof.
- **Access cube** (#2403): `structures/access_cube.kiln.js` (the cube, its lock and the docking saddle, no slab),
  baked to `assets/models/facilities/dry_cube/shell/`, and `structures/access_cube_slab.kiln.js` (the same on its
  0.5 m slab), baked to `assets/models/facilities/dry_cube/shell_slab/`. Both take worn steel (below). The
  generated `dry_cube.tscn` (`tools/cadkit/scenes/dry_cube.py`) instances the first as `Exterior` and places the
  docking collar and the capsule wall hatch on its `dock` and `diver_lock` sockets; no site uses the slab one yet.

## A structure built from another

A program whose first line is `// kit:extends <base>` gets the base's program in front of it, with the base's
`build` renamed `build_<base>` (and `meta`, `meta_<base>`). It calls the base's build, which may take options, and
adds to the root it returns: `access_cube_slab` calls `build_access_cube({ lift: 0.5 })` and adds the slab.

## Worn steel

In the manifest, `infra_metal: {look: painted_steel, name: steel_worn}` writes `materials/steel_worn.tres`, a
`MaterialInstance` of the `painted_steel` look (`wear_blend.gdshader`) on the asset's baked maps, and puts it on
that role's surfaces. A role without an entry keeps its palette role material.

After changing a structure's program, run `structure.py build` again, then `cadkit build <slug>`: cadkit checks
that the baked vault's bounds stay within 0.25 m of the program's massing.
