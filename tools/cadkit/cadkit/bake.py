"""The `bake` option: a filleted high-poly, and a game mesh tessellated straight from the same filleted shapes.

A build script opts in with `bake={"target_triangles": N, "cap": M, "fillet_mm": r}` on `export_solids_glb`. Then:

  - every solid's edges are rounded by `fillet_mm` (`rounded`), so a curvature analysis sees a gradient, not a knife edge;
  - the high-poly (fine tessellation, smooth normals, no budget) is written to the git-ignored `.asset_work/bake/<slug>/`,
    never to the tree; the Blender map bake reads it from there;
  - the game GLB is tessellated from the same filleted shapes with *absolute* deflection (`absolute_tessellate`),
    at the tessellation that comes within `TOLERANCE` of `target_triangles` and never passes `cap`.

The CAD mesher spends triangles where the surface curves, so a coarse tolerance thins flat faces first and keeps the fillets
round, unlike decimating the high-poly. Generalised from the look-dev experiment's `hipoly_hatch.py`.
"""
from __future__ import annotations

from contextlib import contextmanager
from dataclasses import dataclass, replace
from pathlib import Path

import build123d as bd
import numpy as np
from OCP.BRepMesh import BRepMesh_IncrementalMesh
from OCP.BRepTools import BRepTools

from cadkit import library, solids as S

KEYS = ("target_triangles", "cap", "fillet_mm")
DEFAULT_CAP = 30000
TOLERANCE = 0.10                     # the game mesh's triangles come within this fraction of the target
HIGH_TOL_MM, HIGH_ANG = 0.05, 0.08   # the high-poly's tessellation
CREASE_DEG = 60.0
# The coarsest and finest game tessellations: (linear tolerance mm, angular tolerance rad). The search moves between them
# along one parameter (both log-interpolated), because the triangle count follows the angle as much as the tolerance.
COARSE, FINE = (1.5, 0.9), (0.03, 0.2)
SEARCH_STEPS = 14
WORK = library.REPO / ".asset_work" / "bake"


@dataclass(frozen=True)
class Bake:
    target_triangles: int
    cap: int
    fillet_mm: float


def parse(option: dict) -> Bake:
    """Validate a scene's `bake=` option. Raises ValueError naming the problem."""
    if not isinstance(option, dict):
        raise ValueError(f"bake must be a dict with {KEYS}, not {type(option).__name__}")
    unknown = sorted(set(option) - set(KEYS))
    if unknown:
        raise ValueError(f"bake has unknown keys {unknown}; the keys are {KEYS}")
    for k in ("target_triangles", "fillet_mm"):
        if k not in option:
            raise ValueError(f"bake needs {k!r}")
    target, cap, fillet = option["target_triangles"], option.get("cap", DEFAULT_CAP), option["fillet_mm"]
    for name, v in (("target_triangles", target), ("cap", cap)):
        if isinstance(v, bool) or not isinstance(v, int) or v <= 0:
            raise ValueError(f"bake {name} must be a positive integer, not {v!r}")
    if isinstance(fillet, bool) or not isinstance(fillet, (int, float)) or not fillet > 0:
        raise ValueError(f"bake fillet_mm must be a positive number, not {fillet!r}")
    if cap < target:
        raise ValueError(f"bake cap ({cap}) is below target_triangles ({target})")
    return Bake(target, cap, float(fillet))


def rounded(shape: bd.Shape, r: float) -> tuple[bd.Shape, str]:
    """The shape with every edge filleted at r mm or, where OCCT cannot fit r, at 90 % of the largest radius it can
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


def absolute_tessellate(shape: bd.Shape, tol_mm: float = 0.2, ang: float = 0.5) -> tuple[np.ndarray, np.ndarray]:
    """`solids.tessellate` with absolute deflection. cadkit meshes with relative deflection (the tolerance scales with each
    edge's size), which leaves large arcs visibly faceted at a coarse setting; absolute keeps every curve within `tol_mm`
    of the true surface, so triangles go where the eye sees them."""
    BRepTools.Clean_s(shape.wrapped)
    BRepMesh_IncrementalMesh(shape.wrapped, tol_mm, False, ang, False)
    verts, tris = shape.tessellate(tolerance=tol_mm, angular_tolerance=ang)
    return np.array([[v.X, v.Y, v.Z] for v in verts]) / 1000.0, np.array(tris, dtype=np.int64)


@contextmanager
def _absolute():
    saved = S.tessellate
    S.tessellate = absolute_tessellate
    try:
        yield
    finally:
        S.tessellate = saved


def filleted(solids: list[S.Solid], fillet_mm: float) -> tuple[list[S.Solid], list[str]]:
    """The solids with rounded edges and smooth shading, and a log line per solid."""
    out, log = [], []
    for s in solids:
        shape, how = rounded(s.shape, fillet_mm)
        log.append(f"{s.role}: {how}")
        out.append(replace(s, shape=shape, shading="smooth", crease_deg=CREASE_DEG))
    return out, log


def _count(surfs: list[tuple]) -> int:
    return sum(len(sf[1]) for sf in surfs) // 3


def setting(s: float) -> tuple[float, float]:
    """The tessellation at s in [0, 1] between COARSE (0) and FINE (1)."""
    return tuple(float(np.exp(np.log(c) + (np.log(f) - np.log(c)) * s)) for c, f in zip(COARSE, FINE))


def game_surfaces(solids: list[S.Solid], b: Bake) -> tuple[list[tuple], dict]:
    """The surfaces of already-filleted solids at the tessellation whose triangle count is closest to the target without
    passing the cap: found by bisection on one coarse-to-fine parameter (`setting`). Returns
    (surfaces, {"triangles", "tol_mm", "ang"}). Raises ValueError if none comes within `TOLERANCE` of the target."""
    tried: list[tuple[int, float, float, list]] = []
    band = b.target_triangles * TOLERANCE

    def at(tol: float, ang: float) -> int:
        surfs = S.surfaces(solids, tol, ang)
        n = _count(surfs)
        tried.append((n, tol, ang, surfs))
        return n

    with _absolute():
        lo, hi = 0.0, 1.0                       # 0 is the coarsest setting, 1 the finest
        for _ in range(SEARCH_STEPS):
            mid = (lo + hi) / 2
            n = at(*setting(mid))
            if abs(n - b.target_triangles) <= band / 4:
                break
            if n < b.target_triangles:
                lo = mid
            else:
                hi = mid
    ok = [t for t in tried if t[0] <= b.cap]
    if not ok:
        raise ValueError(f"no tessellation is under the bake cap of {b.cap} triangles")
    n, tol, ang, surfs = min(ok, key=lambda t: (abs(t[0] - b.target_triangles), -t[1]))
    if abs(n - b.target_triangles) > band:
        raise ValueError(f"the closest tessellation has {n} triangles, not within {TOLERANCE:.0%} of the target "
                         f"{b.target_triangles} (cap {b.cap})")
    return surfs, {"triangles": n, "tol_mm": tol, "ang": ang}


def write_high(solids: list[S.Solid], slug: str, name: str, work: Path | None = None) -> Path:
    """The high-poly of already-filleted solids, finely tessellated, to `<work>/<slug>/<name>_hi.glb`. Not in the tree."""
    path = (work or WORK) / slug / f"{name}_hi.glb"
    path.parent.mkdir(parents=True, exist_ok=True)
    S.write_glb(path, f"{name}_hi", S.surfaces(solids, HIGH_TOL_MM, HIGH_ANG))
    return path


def bake(solids: list[S.Solid], option: dict, slug: str, name: str, work: Path | None = None) -> tuple[list[tuple], dict]:
    """The whole stage: parse, fillet, write the high-poly out of tree, tessellate the game mesh. Returns the game surfaces
    and a report (`triangles`, `tol_mm`, `ang`, `target_triangles`, `high_poly` path, `fillets` log)."""
    b = parse(option)
    hi, log = filleted(solids, b.fillet_mm)
    high = write_high(hi, slug, name, work)
    surfs, rep = game_surfaces(hi, b)
    return surfs, {**rep, "target_triangles": b.target_triangles, "cap": b.cap, "high_poly": str(high), "fillets": log}
