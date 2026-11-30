"""Vent mussel bed (organics): a dense bed of deep-sea mussels about 1 m across on a slab of dark rock.

Concept #1254: assets/models/organics/vent_mussel_bed/concept/. Rigid: no skeleton, script or behaviour. Frame (organics,
asset_process.md section 1): Y up, base on Y=0, centred on X/Z, front toward +Z.

Each mussel is a closed lens of two smooth valves joined along a sharp rim, standing hinge-down in the rock and leaning
outward from the middle (steeper in the crown, flatter at the edge) with a random roll about its own length. A few
gape: the upper valve swings open about the hinge and shows a dark interior plate. The layout is seeded, so the build is
repeatable. Shells are mostly ochre, some umber (older, darker); the rock is the darkest floor rock.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "vent_mussel_bed", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
SPAN_MM = 1000.0                # across, shells included
SEED = 27039
SHELLS = 72
GAPING = 10
NU, NV = 6, 4                   # valve grid: segments along the length, across the width
ROCK_R_MM = 470.0
ROCK_H_MM = 70.0
HINGE_R_MM = 390.0              # farthest hinge from the centre
SHELL, SHELL_OLD, INTERIOR, ROCK = "organic_ochre", "organic_umber", "organic_cavity", "organic_cavity"


def _unit(v: np.ndarray) -> np.ndarray:
    return v / np.linalg.norm(v)


def _rot(v: np.ndarray, axis: np.ndarray, ang: float) -> np.ndarray:
    """Rodrigues rotation of v about a unit axis."""
    c, s = math.cos(ang), math.sin(ang)
    return v * c + np.cross(axis, v) * s + axis * np.dot(axis, v) * (1 - c)


def _tri(p: list[np.ndarray], out_dir_hint: np.ndarray) -> bd.Face | None:
    """A triangle wound so its normal faces out_dir_hint; None if it is degenerate."""
    n = np.cross(p[1] - p[0], p[2] - p[0])
    if np.linalg.norm(n) < 1e-3:
        return None
    if np.dot(n, out_dir_hint) < 0:
        p = [p[0], p[2], p[1]]
    return bd.Face(bd.Wire.make_polygon([bd.Vector(*q) for q in p], close=True))


def valve(hinge, a, w, n, length, half_w, thick, sign, gape) -> list[bd.Face]:
    """One valve: a smooth cap over the lens outline, on the sign side of the shell plane. gape rotates it about the
    hinge line (axis w) away from the other valve."""
    def pt(u: float, v: float) -> np.ndarray:
        s = math.sin(math.pi * u ** 0.8)
        p = a * (length * u) + w * (half_w * s * v) + n * (sign * thick * s * (1 - v * v))
        return hinge + (_rot(p, w, -sign * gape) if gape else p)
    grid = [[pt(i / NU, -1 + 2 * j / NV) for j in range(NV + 1)] for i in range(NU + 1)]
    hint = _rot(n, w, -sign * gape) * sign if gape else n * sign
    faces = []
    for i in range(NU):
        for j in range(NV):
            q00, q01, q10, q11 = grid[i][j], grid[i][j + 1], grid[i + 1][j], grid[i + 1][j + 1]
            for tri in ([q00, q10, q11], [q00, q11, q01]):
                f = _tri(tri, hint)
                if f is not None:
                    faces.append(f)
    return faces


def plate(hinge, a, w, n, length, half_w) -> list[bd.Face]:
    """The flat dark interior of a gaping shell, in the shell plane, facing +n."""
    faces = []
    pts = []
    for i in range(NU + 1):
        u = i / NU
        s = math.sin(math.pi * u ** 0.8)
        pts.append([hinge + a * (length * u) + w * (half_w * s * (-1 + 2 * j / NV)) for j in range(NV + 1)])
    for i in range(NU):
        for j in range(NV):
            for tri in ([pts[i][j], pts[i + 1][j], pts[i + 1][j + 1]], [pts[i][j], pts[i + 1][j + 1], pts[i][j + 1]]):
                f = _tri(tri, n)
                if f is not None:
                    faces.append(f)
    return faces


def rock_radius(th: np.ndarray) -> np.ndarray:
    return ROCK_R_MM * (1 + 0.07 * np.sin(3 * th + 0.4) + 0.05 * np.sin(5 * th + 2.0) + 0.03 * np.sin(9 * th + 1.1))


def rock() -> list[bd.Face]:
    """A low irregular slab: a lumpy top over a vertical flank, open underneath."""
    segs, fracs = 28, [0.0, 0.4, 0.72, 1.0]
    th = np.arange(segs) * 2 * math.pi / segs
    r_rim = rock_radius(th)

    def top_h(f: float, t: float) -> float:
        lump = 6.0 * math.sin(4 * t + 3 * f) + 4.0 * math.sin(7 * t - 5 * f)
        return ROCK_H_MM * (0.62 + 0.38 * (1 - f * f)) * (0.55 if f == 1.0 else 1.0) + lump * f

    def v(f: float, k: int) -> np.ndarray:
        if f == 0.0:
            return np.array([0.0, top_h(0, 0), 0.0])
        return np.array([f * r_rim[k] * math.sin(th[k]), top_h(f, th[k]), f * r_rim[k] * math.cos(th[k])])
    up = np.array([0.0, 1.0, 0.0])
    faces = []
    for k in range(segs):
        k2 = (k + 1) % segs
        for r in range(len(fracs) - 1):
            f0, f1 = fracs[r], fracs[r + 1]
            if r == 0:
                tris = [[v(0, 0), v(f1, k2), v(f1, k)]]
            else:
                tris = [[v(f0, k), v(f1, k), v(f1, k2)], [v(f0, k), v(f1, k2), v(f0, k2)]]
            faces += [f for f in (_tri(t, up) for t in tris) if f is not None]
        rim, rim2 = v(1.0, k), v(1.0, k2)
        base, base2 = rim * [1, 0, 1], rim2 * [1, 0, 1]
        side_out = np.array([math.sin(th[k] + math.pi / segs), 0.0, math.cos(th[k] + math.pi / segs)])
        for t in ([rim, base, base2], [rim, base2, rim2]):
            f = _tri(t, side_out)
            if f is not None:
                faces.append(f)
    return faces


def solids() -> list[Solid]:
    rng = np.random.default_rng(SEED)
    young, old, inner = [], [], []
    placed: list[np.ndarray] = []
    top_y = ROCK_H_MM * 0.8
    for k in range(SHELLS):
        # hinge position: even-ish spread, no two hinges closer than 70 mm where the dice allow
        for _ in range(60):
            r = HINGE_R_MM * math.sqrt(rng.uniform(0.0, 1.0))
            t = rng.uniform(0, 2 * math.pi)
            h = np.array([r * math.sin(t), top_y - 25.0, r * math.cos(t)])
            if all(np.linalg.norm((h - q)[[0, 2]]) > 48.0 for q in placed):
                break
        placed.append(h)
        frac = r / HINGE_R_MM
        el = math.radians(78.0 - 42.0 * frac + rng.uniform(-9, 9))      # elevation of the length axis
        az = t + rng.uniform(-0.35, 0.35)
        a = np.array([math.cos(el) * math.sin(az), math.sin(el), math.cos(el) * math.cos(az)])
        w = _unit(np.cross(np.array([0.0, 1.0, 0.0]), a))
        roll = rng.uniform(-1.0, 1.0) * 0.9
        w = _rot(w, a, roll)
        n = np.cross(a, w)
        length = rng.uniform(170.0, 230.0)
        half_w = length * rng.uniform(0.24, 0.3)
        thick = half_w * rng.uniform(0.45, 0.6)
        gape = math.radians(rng.uniform(10, 17)) if k < GAPING else 0.0
        bucket = old if rng.uniform() < 0.28 else young
        bucket += valve(h, a, w, n, length, half_w, thick, +1, gape)
        bucket += valve(h, a, w, n, length, half_w, thick, -1, 0.0)
        if gape:
            inner += plate(h, a, w, n, length, half_w)
    out = [Solid(bd.Compound(young), SHELL, shading="smooth"),
           Solid(bd.Compound(old), SHELL_OLD, shading="smooth"),
           Solid(bd.Compound(inner), INTERIOR, shading="smooth"),
           Solid(bd.Compound(rock()), ROCK, shading="smooth")]
    return out


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts = solids()
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 0.5, f"base on Y=0, lowest point {lo[1]:.2f} mm")
    expect(abs((hi[0] - lo[0]) - SPAN_MM) < 100.0 and abs((hi[2] - lo[2]) - SPAN_MM) < 100.0,
           f"about 1 m across: {hi[0] - lo[0]:.0f} x {hi[2] - lo[2]:.0f} mm")
    expect(abs((hi[0] + lo[0]) / 2) < 40.0 and abs((hi[2] + lo[2]) / 2) < 40.0, "centred on X/Z")
    expect(150.0 < hi[1] < 350.0, f"a low bed 15 to 35 cm tall: {hi[1]:.0f} mm")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "VentMusselBed")
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("VentMusselBed")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Vent mussel bed: a static, rigid bed about 1 m across and 25 cm tall of dozens of overlapping "
                   "brown-gold mussel shells (a few gaping) packed on a slab of dark rock. Sits on the floor at Y=0, "
                   "centred on X/Z, front toward +Z. No script.",
        "tags": ["mussel", "mussel bed", "vent", "hydrothermal", "organic", "seabed", "rigid"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(hi[1]),
        "mount": "sits on the floor at Y=0, centred on X/Z, front toward +Z",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's two views (three-quarter from above, side), and a top view."""
    cams = [
        {"name": "concept_primary", "pos": [0.0, 1.0, 1.1], "look_at": [0.0, 0.1, 0.0], "fov": 40.0},
        {"name": "concept_side", "pos": [2.0, 0.15, 0.0], "look_at": [0.0, 0.15, 0.0], "ortho": 0.7},
        {"name": "concept_top", "pos": [0.0, 2.0, 0.0001], "look_at": [0.0, 0.0, 0.0], "ortho": 0.7},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
