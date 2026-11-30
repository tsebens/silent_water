"""bladderwrack: a static bladderwrack (organics, M26). Concept #1229, arc #1443, docs/asset_process.md section 11.

Brief: about 50 cm tall, a small holdfast with its base on Y=0, a short stipe, flat leathery fronds that fork repeatedly,
each with a midrib, and pairs of round air bladders flanking the midribs. Smooth-shaded, olive green-brown.

Frame: centred on X/Z at the origin, front toward +Z; the fan spreads in the XY plane (thin in Z). Modelled Z-up (mm) and
turned into Y-up at the end. Roles, all existing: seaweed_stipe (holdfast, stipe), kelp_olive (fronds, midribs),
kelp_gold (bladders). No new swatch. Rigid: no skeleton, script or behaviour.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb, prism
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "bladderwrack", "organics"
USES: list[str] = []

H = 500.0                      # total height, mm
TOL = 0.02
BUDGET = 8000
CREASE = 70.0
STEPS = 5


def vec(*a: float) -> np.ndarray:
    return np.array(a, dtype=float)


def wire(points: list[np.ndarray]) -> bd.Wire:
    return bd.Wire.make_polygon([bd.Vector(*map(float, p)) for p in points], close=True)


def path(start: np.ndarray, tilt0: float, tilt1: float, length: float, y_drift: float):
    """A line in the fan plane (X right, Z up, tilt from vertical toward +X), tilt eased from tilt0 to tilt1, with a slow
    drift in Y. Returns points and tilts (degrees) at each point."""
    pts, tilts = [start.copy()], [tilt0]
    for i in range(STEPS):
        f = (i + 0.5) / STEPS
        th = tilt0 + (tilt1 - tilt0) * f
        t = vec(math.sin(math.radians(th)), y_drift / length, math.cos(math.radians(th)))
        pts.append(pts[-1] + t * length / STEPS)
        tilts.append(tilt0 + (tilt1 - tilt0) * (i + 1) / STEPS)
    return pts, tilts


def axes(th: float):
    t = vec(math.sin(math.radians(th)), 0, math.cos(math.radians(th)))
    w = vec(math.cos(math.radians(th)), 0, -math.sin(math.radians(th)))
    return t, w, vec(0, 1, 0)


def strap(pts, tilts, w0: float, w1: float, thick: float, bulge: float = 0.0) -> bd.Shape:
    wires = []
    n = len(pts)
    for i, p in enumerate(pts):
        s = i / (n - 1)
        wd = w0 + (w1 - w0) * s + bulge * math.sin(math.pi * s)
        _, w, nrm = axes(tilts[i])
        h = thick / 2 * (1.0 if i < n - 1 else 0.7)
        wires.append(wire([p - wd / 2 * w - h * nrm, p + wd / 2 * w - h * nrm, p + wd / 2 * w + h * nrm, p - wd / 2 * w + h * nrm]))
    return bd.Solid.make_loft(wires, ruled=True)


def tube(pts, tilts, r0: float, r1: float, sides: int = 5) -> bd.Shape:
    wires = []
    n = len(pts)
    for i, p in enumerate(pts):
        r = r0 + (r1 - r0) * i / (n - 1)
        _, w, nrm = axes(tilts[i])
        wires.append(wire([p + r * (math.cos(math.radians(360 / sides * k)) * w + math.sin(math.radians(360 / sides * k)) * nrm) for k in range(sides)]))
    return bd.Solid.make_loft(wires, ruled=True)


def bladder(centre: np.ndarray, r: float) -> bd.Shape:
    wires = []
    for lat in (-75, -38, 0, 38, 75):
        rr, z = r * math.cos(math.radians(lat)), r * math.sin(math.radians(lat))
        wires.append(wire([centre + vec(rr * math.cos(math.radians(45 * (k + .5))), rr * math.sin(math.radians(45 * (k + .5))), z) for k in range(8)]))
    return bd.Solid.make_loft(wires, ruled=True)


def up(shape: bd.Shape) -> bd.Shape:
    return shape.rotate(axis=bd.Axis.X, angle=-90)


def frond(parts, start, tilt, length, width, level: int, y: float, k: float, pairs: tuple[float, ...]) -> None:
    """One strap with a midrib; forks at its tip into two, narrower and shorter."""
    L = length * k
    end_tilt = tilt * 0.55
    pts, tilts = path(start, tilt, end_tilt, L, y)
    w0, w1 = width * 0.4, width * 0.6
    parts.append((strap(pts, tilts, w0, w1, 5.0, bulge=width * 0.38), "kelp_olive"))
    parts.append((strap(pts, tilts, 6.0, 5.0, 8.0), "kelp_olive"))
    for fr in pairs:
        i = max(1, min(STEPS - 1, round(fr * STEPS)))
        _, w, _ = axes(tilts[i])
        f = i / STEPS
        wd = w0 + (w1 - w0) * f + width * 0.38 * math.sin(math.pi * f)
        for sgn in (-1.0, 1.0):
            parts.append((bladder(pts[i] + sgn * wd * 0.27 * w, 10.5 - 1.5 * level), "kelp_gold"))
    if level < 2:
        spread = 26.0 - 4.0 * level
        for j, sgn in enumerate((-1.0, 1.0)):
            if level == 1 and j == 0 and abs(tilt) < 20:
                continue
            frond(parts, pts[-1], end_tilt + sgn * spread, length * 0.62, width * 0.72, level + 1, y * 0.5 - sgn * 6.0, k,
                  (0.55,) if level == 0 else ())


def plant(k: float):
    parts: list[tuple[bd.Shape, str]] = []
    parts.append((prism(8, 62.0, 18.0, chamfer_top=8.0, rotation_deg=22.5), "seaweed_stipe"))
    for i in range(6):
        a = 360.0 / 6 * i
        parts.append((bladder(vec(48 * math.cos(math.radians(a)), 48 * math.sin(math.radians(a)), 16.0), 10.0), "seaweed_stipe"))
    spts, stilts = path(vec(0, 0, 10.0), 0.0, 0.0, 24.0, 0.0)
    parts.append((tube(spts, stilts, 11.0, 7.0), "seaweed_stipe"))
    top = spts[-1]
    prim = [(-50.0, 190.0, 46.0, -9.0), (-26.0, 215.0, 50.0, 7.0), (-3.0, 230.0, 52.0, -4.0),
            (21.0, 220.0, 50.0, 9.0), (47.0, 190.0, 46.0, -7.0)]
    for tilt, length, width, y in prim:
        frond(parts, top + vec(0, y * 0.2, 0), tilt, length, width, 0, y, k, (0.35, 0.65, 0.9))
    return parts


def solids() -> list[Solid]:
    k = 1.0
    for _ in range(3):  # a fixed number of fitting passes so the mesh cannot flip on float noise
        parts = plant(k)
        top = max(bbox_mm(up(s))[1][1] for s, _ in parts)
        k = round(k * (H / top) ** 1.0, 4)
    parts = plant(k)
    lift = -min(bbox_mm(up(s))[0][1] for s, _ in parts)
    return [Solid(up(s).moved(bd.Location((0, lift, 0))), role, shading="smooth", crease_deg=CREASE) for s, role in parts]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sol = solids()
    lo = [min(bbox_mm(s.shape)[0][i] for s in sol) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in sol) for i in range(3)]
    expect(abs(lo[1]) < 0.01, f"base on Y=0, not {lo[1]:.2f} mm")
    expect(abs(hi[1] - H) <= TOL * H, f"{hi[1]:.0f} mm tall; the brief says {H:.0f} mm +/- 2 %")
    expect(lo[0] < 0.0 < hi[0] and lo[2] < 0.0 < hi[2], f"bounds enclose the origin: x {lo[0]:.0f}..{hi[0]:.0f}, z {lo[2]:.0f}..{hi[2]:.0f}")
    for s in sol:
        expect(s.shape.is_valid and s.shape.volume > 0.0, "every part is a valid solid")
    rep = export_solids_glb(sol, d / f"{SLUG}.glb", "Bladderwrack")
    tris = rep["triangles"]
    expect(tris <= BUDGET, f"{tris} triangles; the budget is {BUDGET}")
    s = Scene("Bladderwrack")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Bladderwrack, 50 cm tall: a small holdfast, a short stipe and flat olive fronds that fork repeatedly, each "
                   "with a midrib and pairs of round air bladders, fanned out facing +Z. Static, smooth-shaded; no script.",
        "tags": ["organic", "seaweed", "bladderwrack", "flora", "rigid", "fronds", "bladders"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0], 1), round(hi[2] - lo[2], 1)],
        "stand_out_mm": round(hi[1], 1),
        "mount": "holdfast on Y=0, centred on X/Z at the origin; the fan faces +Z; no behaviour",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    c = [0.0, 0.26, 0.0]
    cams = [
        {"name": "concept_primary", "pos": [0.5, 0.45, 1.4], "look_at": c, "fov": 40.0},
        {"name": "concept_front", "pos": [0.0, 0.26, 3.0], "look_at": c, "ortho": 0.62},
        {"name": "concept_side", "pos": [3.0, 0.26, 0.0], "look_at": c, "ortho": 0.62},
        {"name": "fronds", "pos": [0.15, 0.4, 0.5], "look_at": [0.0, 0.33, 0.0], "fov": 45.0},
        {"name": "base", "pos": [0.2, 0.12, 0.3], "look_at": [0.0, 0.05, 0.0], "fov": 45.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
