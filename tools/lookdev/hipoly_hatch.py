"""High-poly export of the capsule wall hatch for the look-dev wear experiment (#TBD).

    uv run --project tools/cadkit python tools/lookdev/hipoly_hatch.py [--side left] [--fillet 3] [--out DIR]

Builds the hatch's frame and leaf from the cadkit scene script (`tools/cadkit/scenes/capsule_wall_hatch.py`), rounds
their edges with small fillets (so a curvature analysis sees a gradient instead of a knife edge), tessellates them finely
with smooth normals, and writes one GLB per part with no triangle budget. The cadkit tree is not touched: the output goes
to the git-ignored `.asset_work/lookdev/capsule_wall_hatch/hi/` by default (the files are tens of MB). Blender then decimates and bakes from it
(`tools/lookdev/bake_wear_maps.py`).
"""
import argparse
import importlib.util
import sys
from dataclasses import replace
from pathlib import Path

import build123d as bd

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "cadkit"))
from cadkit import solids as S  # noqa: E402


def load_scene():
    p = ROOT / "tools" / "cadkit" / "scenes" / "capsule_wall_hatch.py"
    spec = importlib.util.spec_from_file_location("capsule_wall_hatch", p)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def rounded(shape: bd.Shape, r: float) -> tuple[bd.Shape, str]:
    """The shape with every edge filleted at r mm, or, where OCCT cannot fit r, at 90 % of the largest radius it can
    (`max_fillet`). Returns the shape and what was done, for the log."""
    edges = shape.edges()
    try:
        out = bd.fillet(edges, r)
        if out.is_valid:
            return out, f"r={r:g}"
    except Exception:
        pass
    try:
        mx = shape.max_fillet(edges, tolerance=0.05, max_iterations=30)
        rr = min(r, 0.9 * mx)
        if rr > 0.2:
            out = bd.fillet(edges, rr)
            if out.is_valid:
                return out, f"r={rr:.2f} (largest that fits)"
    except Exception as e:
        return shape, f"left sharp ({type(e).__name__})"
    return shape, "left sharp"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--side", default="left", choices=["left", "right"])
    ap.add_argument("--fillet", type=float, default=3.0, help="fillet radius in mm")
    ap.add_argument("--tol", type=float, default=0.05, help="tessellation tolerance in mm")
    ap.add_argument("--ang", type=float, default=0.08, help="angular tolerance in radians")
    ap.add_argument("--out", default=str(ROOT / ".asset_work" / "lookdev" / "capsule_wall_hatch" / "hi"))
    a = ap.parse_args()
    m = load_scene()
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    parts = {"frame": m.frame_solids(a.side), "leaf": m.leaf_body_solids(a.side) + m.handle_solids(a.side)}
    for name, sols in parts.items():
        hi = []
        for s in sols:
            shape, how = rounded(s.shape, a.fillet)
            print(f"  {name} {s.role}: {how}")
            hi.append(replace(s, shape=shape, shading="smooth", crease_deg=60.0))
        glb = out / f"capsule_wall_hatch_{a.side}_{name}_hi.glb"
        surfs = S.surfaces(hi, a.tol, a.ang)
        S.write_glb(glb, f"CapsuleWallHatch_{name}", surfs)
        print(f"{glb.name}: {sum(len(sf[1]) for sf in surfs) // 3} triangles")


if __name__ == "__main__":
    main()
