# Scout hull: the inline Blender pass (#2260)

A hand-run pass over the cadkit scout shell. cadkit keeps the shape (the program, the loft, the seats, the seam and well layout); Blender adds what cadkit struggles with: a skin of separate panels with real gaps, hardened bevelled edges, recessed wells, UVs and tangents. It isn't part of `cadkit build` and writes nothing under `assets/`.

Run from the repository root (Blender 4.5):

```bash
uv run --project tools/cadkit python tools/blender_pass/scout_hull/export_base.py .asset_work/scout_hull_pass/base
```

```bash
blender -b --factory-startup -P tools/blender_pass/scout_hull/hull_pass.py -- .asset_work/scout_hull_pass/base assets/models .asset_work/scout_hull_pass/out
```

The first writes the smooth body with its seats cut, the bands, each seam's cutter and the well points (about a minute). The second builds the panels, places cadkit's own components from `scout_exterior.tscn`, writes `scout_hull_pass.glb` (the hull only) and renders four views in the render style (`docs/render_style.md`). Add `norender` to skip the renders (the build is then about 5 s), or `nocomp` to leave the components out.

The materials in the script are stand-ins for the palette roles, for the renders only.
