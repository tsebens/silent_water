# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "scikit-image", "trimesh", "pillow", "build123d==0.13.0"]
# ///
"""Tune one scripted part against its lump of the template, then snap its numbers (#2262).

    uv run fit_part.py <parts/part.py> <template_dir> <bottom_up_dir> <out_dir>

A part script gives PARAMS (first guess, bounds, snap step) and build(params) -> named build123d solids in the sub
frame, metres. The score is the share of the lump the part covers, charged for any of the part that sticks out of the
whole template. Part of the part that sits inside another part of the template (the hull under a pod) costs nothing.
Reports that score for the fitter's version, the first guess, the tuned numbers and the snapped numbers.
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import sys
import time
from pathlib import Path

import numpy as np
import trimesh
from scipy import ndimage as ndi
from scipy.optimize import minimize

from template_fit import Grid

MARGIN_M = 0.15


def load_part(path: Path):
    spec = importlib.util.spec_from_file_location(path.stem, path)
    mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
    return mod


def to_mesh(shape, tol: float = 0.004, ang: float = 0.35) -> trimesh.Trimesh:
    if isinstance(shape, trimesh.Trimesh):
        return shape
    verts, tris = shape.tessellate(tol, ang)
    return trimesh.Trimesh(np.array([[v.X, v.Y, v.Z] for v in verts]), np.array(tris), process=True)


def voxels(meshes: list[trimesh.Trimesh], grid: Grid) -> np.ndarray:
    out = np.zeros(grid.shape, bool)
    for m in meshes:
        occ, _ = grid.occupancy(m, min_count=max(1e5, m.area / grid.pitch ** 2 * 40))   # dense enough that the skin has no pinholes to leak through
        out |= ndi.binary_fill_holes(occ)
    return out


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("part"); ap.add_argument("template"); ap.add_argument("bottom_up"); ap.add_argument("out")
    ap.add_argument("--evals", type=int, default=500)
    args = ap.parse_args()
    out = Path(args.out); out.mkdir(parents=True, exist_ok=True)
    sys.path.insert(0, str(Path(args.part).resolve().parent))
    part = load_part(Path(args.part))
    lump_dir = Path(args.bottom_up) / "lumps" / part.LUMP
    z = np.load(lump_dir / "solid.npz")
    lump, grid = z["solid"].copy(), Grid(z["origin"], z["shape"], float(z["pitch"]))
    pad = int(round(MARGIN_M / grid.pitch))          # room round the lump, so a part that overshoots it still fills solid
    lump = np.pad(lump, pad)
    grid = Grid(grid.origin - pad * grid.pitch, lump.shape, grid.pitch)
    t = np.load(Path(args.template) / "solid.npz")
    off = np.round((grid.origin - t["origin"]) / grid.pitch).astype(int)
    whole = np.zeros(grid.shape, bool)
    lo, hi = np.maximum(off, 0), np.minimum(off + grid.shape, t["shape"])
    whole[tuple(slice(a - o, b - o) for a, b, o in zip(lo, hi, off))] = t["solid"][tuple(slice(a, b) for a, b in zip(lo, hi))]
    k = getattr(part, "GRID_STEP", 1)              # a large part can be tuned on a coarser grid
    if k > 1:
        lump, whole = lump[::k, ::k, ::k], whole[::k, ::k, ::k]
        grid = Grid(grid.origin, lump.shape, grid.pitch * k)
    if "y_min" in getattr(part, "KEEP", {}):
        ys = grid.origin[1] + (np.arange(grid.shape[1]) + 0.5) * grid.pitch
        lump[:, ys < part.KEEP["y_min"], :] = False
    names = list(part.PARAMS)
    first = np.array([part.PARAMS[n][0] for n in names])
    low = np.array([part.PARAMS[n][1] for n in names]); high = np.array([part.PARAMS[n][2] for n in names])
    step = np.array([part.PARAMS[n][3] for n in names])

    def score_solid(solid: np.ndarray) -> dict:
        cover, spill = (solid & lump).sum(), (solid & ~whole).sum()
        return {"score": round(float(cover / (lump.sum() + spill)), 4), "lump_covered": round(float(cover / lump.sum()), 4),
                "spill_m3": round(float(spill * grid.pitch ** 3), 4)}

    def meshes(x: np.ndarray) -> dict[str, trimesh.Trimesh]:
        return {k: to_mesh(s) for k, s in part.build(dict(zip(names, map(float, x)))).items()}

    count = [0]
    check = getattr(part, "check", None)             # optional: design rules the numbers must keep
    def loss(u: np.ndarray) -> float:
        count[0] += 1
        x = low + np.clip(u, 0, 1) * (high - low)
        if check and not check(dict(zip(names, map(float, x)))):
            return 1.0
        try:
            return 1.0 - score_solid(voxels(list(meshes(x).values()), grid))["score"]
        except Exception:
            return 1.0                                   # a combination that will not build is simply a bad one

    t0 = time.time()
    report = {"part": part.NAME, "lump": part.LUMP, "mirror": bool(getattr(part, "MIRROR", False)), "lump_m3": round(float(lump.sum() * grid.pitch ** 3), 4)}
    if (lump_dir / "fitter.glb").exists():             # decompose.py's own shape for the lump, where there is one, to compare against
        fitter = trimesh.load(lump_dir / "fitter.glb", force="scene")
        report["fitter"] = {**score_solid(voxels(list(fitter.geometry.values()), grid)),
                            "triangles": int(sum(len(g.faces) for g in fitter.geometry.values())), "parts": len(fitter.geometry)}
    u0 = (first - low) / (high - low)
    res = minimize(loss, u0, method="Powell", bounds=[(0, 1)] * len(names), options={"maxfev": args.evals, "xtol": 0.01, "ftol": 1e-4})
    tuned = low + np.clip(res.x, 0, 1) * (high - low)
    snapped = np.clip(np.round(tuned / step) * step, low, high)
    if check and not check(dict(zip(names, map(float, snapped)))):
        snapped = tuned                              # rounding broke a rule: keep the tuned numbers, and say so
        report["snap_skipped"] = True
    for label, x in (("first_guess", first), ("tuned", tuned), ("snapped", snapped)):
        ms = meshes(x)
        report[label] = {**score_solid(voxels(list(ms.values()), grid)), "triangles": int(sum(len(m.faces) for m in ms.values())),
                         "params": {n: round(float(v), 4) for n, v in zip(names, x)}}
    report["evaluations"], report["seconds"] = count[0], round(time.time() - t0)
    scene = trimesh.Scene()
    for k, m in meshes(snapped).items():
        scene.add_geometry(m, node_name=f"{part.NAME}/{k}", geom_name=f"{part.NAME}/{k}")
    scene.export(out / f"{part.NAME}.glb")
    (out / f"{part.NAME}.json").write_text(json.dumps(report, indent=1) + "\n")
    print(json.dumps(report, indent=1))


if __name__ == "__main__":
    main()
