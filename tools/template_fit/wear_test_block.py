# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "trimesh", "build123d==0.13.0"]
# ///
"""Make a small test piece for the edge-wear paint shader, laid out like a scripted model's work folder (#2262).

    uv run wear_test_block.py <scout_work_dir> <block_work_dir>

A 1 m cube with one corner lopped off, a trim band round it and a smaller dark step standing on it, so it has open
faces, outside edges of several angles, a three-way corner, an enclosed crease and all three coat finishes. Writes
model/parts/wear_block.glb and model/model.json as build_model.py would, and links material_library to the scout's.

Then:  uv run bake_parts.py <block>/model <block>/baked   and   uv run godot_export.py <block> <asset_dir>
"""
import json
import sys
from pathlib import Path

import build123d as bd
import numpy as np
import trimesh

FINISHES = {"Band": "trim", "Step": "dark"}


def shapes() -> dict[str, bd.Shape]:
    cube = bd.Pos(0, 0.5, 0) * bd.Box(1, 1, 1)
    corner, inward = bd.Vector(0.5, 1.0, -0.5), bd.Vector(-1, -1, 1).normalized()
    cube = bd.split(cube, bisect_by=bd.Plane(origin=corner + inward * 0.2, z_dir=inward), keep=bd.Keep.TOP)      # one corner lopped off
    step = bd.Pos(-0.2, 1.15, 0.2) * bd.Box(0.5, 0.3, 0.5)
    band = (bd.Pos(0, 0.3, 0) * bd.Box(1.04, 0.12, 1.04)) - (bd.Pos(0, 0.3, 0) * bd.Box(1.0, 0.2, 1.0))      # a 2 cm strap round the cube
    return {"Cube": cube, "Band": band, "Step": step}


def mesh(shape: bd.Shape, tol: float) -> trimesh.Trimesh:
    v, t = shape.tessellate(tol, 0.2)
    return trimesh.Trimesh(np.array([[p.X, p.Y, p.Z] for p in v]), np.array(t), process=True)


def main() -> None:
    scout, out = Path(sys.argv[1]), Path(sys.argv[2])
    (out / "model/parts").mkdir(parents=True, exist_ok=True)
    low = {n: mesh(s, 0.01) for n, s in shapes().items()}
    scene = trimesh.Scene()
    for n, m in low.items():
        scene.add_geometry(m, node_name=n, geom_name=n)
    scene.export(out / "model/parts/wear_block.glb")
    (out / "model/model.json").write_text(json.dumps({"parts": [{"part": "wear_block", "mirror": False, "solids": {n: len(m.faces) for n, m in low.items()},
                                                                 "materials": FINISHES}]}, indent=1) + "\n")
    link = out / "material_library"
    if not link.exists():
        link.symlink_to((scout / "material_library").resolve())
    print({n: len(m.faces) for n, m in low.items()})


if __name__ == "__main__":
    main()
