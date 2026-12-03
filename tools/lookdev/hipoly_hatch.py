"""High-poly export of the capsule wall hatch for the look-dev wear experiment (#TBD).

    uv run --project tools/cadkit python tools/lookdev/hipoly_hatch.py [--side left] [--fillet 3] [--out DIR]

Builds the hatch's frame and leaf from the cadkit scene script (`tools/cadkit/scenes/capsule_wall_hatch.py`), rounds
their edges with small fillets (so a curvature analysis sees a gradient instead of a knife edge), tessellates them finely
with smooth normals, and writes one GLB per part with no triangle budget. The cadkit tree is not touched: the output goes
to the git-ignored `.asset_work/lookdev/capsule_wall_hatch/hi/` by default (the files are tens of MB). Blender then decimates and bakes from it
(`tools/lookdev/bake_wear_maps.py`).

With `--target N` (and `--cap`), it instead writes the model itself at about N triangles, frame and leaf together,
tessellated straight from the same filleted shapes, as `<slug>_<part>.glb` in the asset layout (`assets/palette/README.md`);
`bake_wear_maps.py --low` bakes its maps into `maps/` beside it.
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
    ap.add_argument("--target", type=int, default=0,
                    help="instead of the high-poly, write the model at about this many triangles (frame and leaf "
                         "together), tessellated straight from the filleted CAD shapes, as <part>_t<N>k.glb")
    ap.add_argument("--cap", type=int, default=30000, help="with --target: never more triangles than this")
    a = ap.parse_args()
    m = load_scene()
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    parts = {"frame": m.frame_solids(a.side), "leaf": m.leaf_body_solids(a.side) + m.handle_solids(a.side)}
    hi_parts = {}
    for name, sols in parts.items():
        hi = []
        for s in sols:
            shape, how = rounded(s.shape, a.fillet)
            print(f"  {name} {s.role}: {how}")
            hi.append(replace(s, shape=shape, shading="smooth", crease_deg=60.0))
        hi_parts[name] = hi
    if a.target:
        write_target(hi_parts, a, out)
        return
    for name, hi in hi_parts.items():
        glb = out / f"capsule_wall_hatch_{a.side}_{name}_hi.glb"
        surfs = S.surfaces(hi, a.tol, a.ang)
        S.write_glb(glb, f"CapsuleWallHatch_{name}", surfs)
        print(f"{glb.name}: {sum(len(sf[1]) for sf in surfs) // 3} triangles")


# Coarse to fine: (linear tolerance mm, angular tolerance rad). The CAD mesher spends triangles where the surface curves,
# so a coarser tolerance thins flat faces first and keeps the fillets round (unlike decimating the high-poly).
TESSELLATIONS = [(1.0, 0.8), (0.8, 0.8), (0.6, 0.8), (0.5, 0.7), (0.4, 0.7), (0.3, 0.6), (0.25, 0.6), (0.2, 0.5),
                 (0.15, 0.5), (0.1, 0.4)]


def absolute_tessellate(shape: bd.Shape, tol_mm: float = 0.2, ang: float = 0.5):
    """cadkit's `tessellate`, but with absolute deflection: cadkit meshes with relative deflection (the tolerance scales
    with each edge's size), which leaves large arcs, like the collar's capsule ends, visibly faceted at a coarse
    setting. Absolute keeps every curve within tol_mm of the true surface, so triangles go where the eye sees them."""
    from OCP.BRepMesh import BRepMesh_IncrementalMesh
    from OCP.BRepTools import BRepTools
    import numpy as np
    BRepTools.Clean_s(shape.wrapped)
    BRepMesh_IncrementalMesh(shape.wrapped, tol_mm, False, ang, False)
    verts, tris = shape.tessellate(tolerance=tol_mm, angular_tolerance=ang)
    return np.array([[v.X, v.Y, v.Z] for v in verts]) / 1000.0, np.array(tris, dtype=np.int64)


def write_target(hi_parts: dict, a, out: Path) -> None:
    """Write the parts at the tessellation whose total is closest to `a.target` without passing `a.cap`. Deflection is
    absolute here (`absolute_tessellate`)."""
    S.tessellate = absolute_tessellate
    best = None
    for tol, ang in TESSELLATIONS:
        surfs = {k: S.surfaces(v, tol, ang) for k, v in hi_parts.items()}
        n = sum(sum(len(sf[1]) for sf in ss) // 3 for ss in surfs.values())
        print(f"  tol {tol} mm, ang {ang}: {n} triangles")
        if n <= a.cap and (best is None or abs(n - a.target) < abs(best[0] - a.target)):
            best = (n, tol, ang, surfs)
        if n > a.cap:
            break
    if best is None:
        raise SystemExit(f"no tessellation is under the cap of {a.cap} triangles")
    n, tol, ang, surfs = best
    for name, ss in surfs.items():
        glb = out / f"capsule_wall_hatch_{a.side}_{name}.glb"
        S.write_glb(glb, f"CapsuleWallHatch_{name}", ss)
        print(f"{glb.name}: {sum(len(sf[1]) for sf in ss) // 3} triangles (tol {tol} mm, ang {ang})")
    print(f"total {n} triangles (target {a.target}, cap {a.cap})")


if __name__ == "__main__":
    main()
