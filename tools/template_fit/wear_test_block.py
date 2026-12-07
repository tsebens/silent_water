# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "trimesh", "pillow", "build123d==0.13.0"]
# ///
"""Make a small test piece for the edge-wear paint shader, laid out like a scripted model's work folder (#2262).

    uv run wear_test_block.py <scout_work_dir> <block_work_dir>

A 1 m cube with one corner lopped off and a smaller step standing on it, so it has open faces, outside edges of
several angles, a three-way corner and an enclosed crease. Writes what bake_parts.py and godot_export.py expect:

- model/parts/wear_block.glb and model/model.json: the plain shapes (the game mesh);
- baked/source_symmetric.glb: the "source" to bake from, here the same shapes with 15 mm rounded edges, finely
  meshed and coloured like the scout's source: body grey, a trim band round the cube, the step in the dark finish;
- regions/regions.json (copied from the scout, for the colour groups) and material_library (linked to the scout's).

Then:  uv run bake_parts.py - <block>/model <block>/baked   and   uv run godot_export.py <block> <asset_dir>
"""
import json
import shutil
import sys
from pathlib import Path

import build123d as bd
import numpy as np
import trimesh
from PIL import Image

BODY, TRIM, DARK = (0x63, 0x67, 0x6a), (0x8a, 0x61, 0x34), (0x26, 0x2d, 0x33)        # the scout's own group colours


def shapes(fillet: float) -> dict[str, bd.Shape]:
    cube = bd.Pos(0, 0.5, 0) * bd.Box(1, 1, 1)
    corner, inward = bd.Vector(0.5, 1.0, -0.5), bd.Vector(-1, -1, 1).normalized()
    cube = bd.split(cube, bisect_by=bd.Plane(origin=corner + inward * 0.2, z_dir=inward), keep=bd.Keep.TOP)      # one corner lopped off
    step = bd.Pos(-0.2, 1.15, 0.2) * bd.Box(0.5, 0.3, 0.5)
    if fillet:
        cube = bd.fillet(cube.edges(), fillet); step = bd.fillet(step.edges(), fillet)
    return {"Cube": cube, "Step": step}


def mesh(shape: bd.Shape, tol: float) -> trimesh.Trimesh:
    v, t = shape.tessellate(tol, 0.2)
    return trimesh.Trimesh(np.array([[p.X, p.Y, p.Z] for p in v]), np.array(t), process=True)


def main() -> None:
    scout, out = Path(sys.argv[1]), Path(sys.argv[2])
    for d in ("model/parts", "baked", "regions"):
        (out / d).mkdir(parents=True, exist_ok=True)
    low = {n: mesh(s, 0.01) for n, s in shapes(0.0).items()}
    scene = trimesh.Scene()
    for n, m in low.items():
        scene.add_geometry(m, node_name=n, geom_name=n)
    scene.export(out / "model/parts/wear_block.glb")
    (out / "model/model.json").write_text(json.dumps({"parts": [{"part": "wear_block", "mirror": False, "solids": {n: len(m.faces) for n, m in low.items()}}]}, indent=1) + "\n")
    # The source: rounded, fine, with a three-colour texture looked up per face.
    swatch = Image.new("RGB", (48, 16)); px = swatch.load()
    for i, c in enumerate((BODY, TRIM, DARK)):
        for x in range(16):
            for y in range(16):
                px[i * 16 + x, y] = c
    material = trimesh.visual.material.PBRMaterial(baseColorTexture=swatch, metallicFactor=0.0, roughnessFactor=0.6)
    source = trimesh.Scene()
    for n, s in shapes(0.015).items():
        m = mesh(s, 0.0005)
        v, f = trimesh.remesh.subdivide_to_size(m.vertices, m.faces, 0.02)
        tri = v[f]; mid = tri.mean(1)
        which = np.full(len(f), 2 if n == "Step" else 0)
        if n == "Cube":
            which[(mid[:, 1] > 0.55) & (mid[:, 1] < 0.70)] = 1
        uv = np.repeat(np.c_[(which * 16 + 8) / 48.0, np.full(len(f), 0.5)], 3, axis=0)
        fine = trimesh.Trimesh(tri.reshape(-1, 3), np.arange(len(f) * 3).reshape(-1, 3), process=False)
        fine.visual = trimesh.visual.TextureVisuals(uv=uv, material=material)
        source.add_geometry(fine, node_name=n, geom_name=n)
    source.export(out / "baked/source_symmetric.glb")
    shutil.copy(scout / "regions/regions.json", out / "regions/regions.json")
    link = out / "material_library"
    if not link.exists():
        link.symlink_to((scout / "material_library").resolve())
    print({n: len(m.faces) for n, m in low.items()})


if __name__ == "__main__":
    main()
