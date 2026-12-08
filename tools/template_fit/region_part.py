# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "scikit-image", "trimesh", "pillow", "networkx", "build123d==0.13.0"]
# ///
"""Build a part whose numbers came from a colour region, and say how well its surface agrees with that region (#2262).

    uv run region_part.py <parts/part.py> <template_dir> <regions_dir> <out_dir> [--model <model.glb>]

For parts the volume scorer cannot judge (glass, painted panels). Builds the part at its first-guess numbers, then
measures two things against the region regions.py marked on the template skin: how far the region's points are from
the part's first solid (the surface that should lie on the region), and how much of that solid's outward surface
lands inside the region. Writes <part>.glb and <part>.json; with --model, also the model with the part added and
a sheet of it.
"""
import argparse
import json
from pathlib import Path

import numpy as np
import trimesh
from scipy.spatial import cKDTree

from fit_part import load_part, to_mesh
from template_fit import load_mesh, render_sheet

TESSELLATION = (0.01, 0.5)          # coarser than fit_part's: a sphere at 4 mm costs thousands of triangles


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("part"); ap.add_argument("template"); ap.add_argument("regions"); ap.add_argument("out"); ap.add_argument("--model", default=None)
    args = ap.parse_args()
    part, out = load_part(Path(args.part)), Path(args.out); out.mkdir(parents=True, exist_ok=True)
    params = {k: v[0] for k, v in part.PARAMS.items()}
    meshes = {n: to_mesh(s, *TESSELLATION) for n, s in part.build(params).items()}
    skin = load_mesh(Path(args.template) / "skin.glb")
    inside = np.load(Path(args.regions) / "skin_labels.npz")[part.REGION]
    face = next(iter(meshes.values()))
    pts, _ = trimesh.sample.sample_surface(face, 200000, seed=3)
    # Region -> part: distance from each region point to the part's surface (to the nearest of its sample points).
    gap, _ = cKDTree(pts).query(skin.vertices[inside])
    # Part -> region: points on the part's surface that show on the skin (within 5 cm of it); is the skin there in the region?
    d, near = cKDTree(skin.vertices).query(pts)
    shows = d < 0.05
    report = {"part": part.NAME, "region": part.REGION, "params": params,
              "triangles": {n: int(len(m.faces)) for n, m in meshes.items()},
              "region_to_part_cm": {"mean": round(float(gap.mean() * 100), 2), "p95": round(float(np.quantile(gap, 0.95) * 100), 2),
                                    "within_3cm": round(float((gap < 0.03).mean()), 3)},
              "part_surface_showing": round(float(shows.mean()), 3),
              "showing_surface_in_region": round(float(inside[near[shows]].mean()), 3)}
    scene = trimesh.Scene()
    for n, m in meshes.items():
        scene.add_geometry(m, node_name=n, geom_name=n)
    scene.export(out / f"{part.NAME}.glb")
    (out / f"{part.NAME}.json").write_text(json.dumps(report, indent=1) + "\n")
    if args.model:
        tints = {0: (70, 150, 235), 1: (245, 200, 40)}
        whole = trimesh.load(args.model, force="scene")
        for g in whole.geometry.values():
            g.visual = trimesh.visual.ColorVisuals(g, face_colors=[165, 168, 172, 255])
        for i, (n, m) in enumerate(meshes.items()):
            c = m.copy(); c.visual = trimesh.visual.ColorVisuals(c, face_colors=[*tints.get(i, (200, 90, 60)), 255])
            whole.add_geometry(c, node_name=n, geom_name=n)
        whole.export(out / f"model_with_{part.NAME}.glb")
        render_sheet(out / f"model_with_{part.NAME}.glb", out / f"sheet_model_with_{part.NAME}.png", f"Scripted model with the {part.NAME} from its colour region", None)
    print(json.dumps(report, indent=1))


if __name__ == "__main__":
    main()
