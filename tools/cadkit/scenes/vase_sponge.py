"""Vase sponge (organics): three tapering tubes joined at the base, each flaring to an open hollow rim, about 40 cm tall.

Concept #1245: assets/models/organics/vase_sponge/concept/. Rigid: no skeleton, script or behaviour. Frame (organics,
asset_process.md section 1): Y up, base on Y=0, centred on X/Z, the tubes fanning in the XY plane, front toward +Z.

Each tube is a lofted ring surface along a curved centreline: a narrow stalk widening in a trumpet flare to the rim.
The outer wall carries long ridges (angular modulation that fades toward the rim) and shallow pores (Gaussian dents at
seeded spots). The rim is a thin rounded lip, then the inner wall drops into a cavity closed by a cap, so the inside
shows. The base ends are joined by overlapping, and clamped to Y=0. One lavender role (organic_jelly_bell, which is
life_violet), smooth-shaded open shells of triangles.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "vase_sponge", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
HEIGHT_MM = 400.0
BODY = "organic_jelly_bell"
SIDES, RINGS = 32, 24
SEED = 11

# (base x, base z, lean in X, lean in Z, height, base radius, rim radius): the tall one at the back, two shorter
# ones leaning out in front of it (concept: left and right).
TUBES = [
    (0.0, -10.0, 0.02, -0.03, 395.0, 30.0, 66.0),
    (-12.0, 12.0, -0.30, 0.08, 250.0, 26.0, 56.0),
    (14.0, 10.0, 0.28, 0.12, 290.0, 28.0, 60.0),
]


def unit(v: np.ndarray) -> np.ndarray:
    return v / np.linalg.norm(v)


def centre(tube: tuple, t: float) -> np.ndarray:
    bx, bz, lx, lz, h, *_ = tube
    return np.array([bx + lx * h * t ** 1.8, h * t * (1.0 - 0.25 * (abs(lx) + abs(lz)) * t), bz + lz * h * t ** 1.8])


def frame(tube: tuple, t: float) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    e = 1e-3
    T = unit(centre(tube, min(t + e, 1.0)) - centre(tube, max(t - e, 0.0)))
    ref = np.array([0.0, 0.0, 1.0]) if abs(T[2]) < 0.9 else np.array([1.0, 0.0, 0.0])
    N = unit(np.cross(T, ref))
    return T, N, np.cross(T, N)


def radius(tube: tuple, t: float) -> float:
    r0, r1 = tube[5], tube[6]
    return r0 + (r1 - r0) * (0.25 * t + 0.75 * t ** 2.2)


def pores(rng, count: int) -> list[tuple[float, float, float]]:
    """Seeded pore sites as (angle, t, size); t is kept off the bottom and the rim."""
    return [(rng.uniform(0, 2 * math.pi), rng.uniform(0.12, 0.88), rng.uniform(0.07, 0.13)) for _ in range(count)]


def wall(tube: tuple, t: float, th: float, sites, phase: float) -> float:
    """Outer radius at (t, angle): the profile, long ridges (strongest low down) and pore dents."""
    r = radius(tube, t)
    r *= 1.0 + 0.09 * (1.0 - 0.4 * t) * math.cos(7.0 * th + phase) + 0.025 * math.cos(13.0 * th + 2.0 * phase + 4.0 * t)
    for a, pt, sz in sites:
        d = ((math.atan2(math.sin(th - a), math.cos(th - a)) * 0.9) ** 2 + ((t - pt) * 2.4) ** 2) / (sz * sz)
        r -= 5.5 * math.exp(-d)
    return r


def solids() -> list[Solid]:
    rng = np.random.default_rng(SEED)
    tris: list[tuple] = []

    def add(tri, ref, away=True):
        """Append a triangle wound so its normal points away from (or, with away=False, toward) ref."""
        p = [np.array([x, max(y, 0.0), z]) for x, y, z in tri]
        q = np.cross(p[1] - p[0], p[2] - p[0])
        out = float(np.dot(q, (p[0] + p[1] + p[2]) / 3.0 - ref)) > 0
        tris.append(tuple(p) if out == away else (p[0], p[2], p[1]))

    def grid(rings, ref_of, away):
        for k in range(len(rings) - 1):
            for j in range(SIDES):
                j2 = (j + 1) % SIDES
                a, b, c, d = rings[k][j], rings[k + 1][j], rings[k + 1][j2], rings[k][j2]
                add((a, b, c), ref_of(k), away)
                add((a, c, d), ref_of(k), away)

    for ti, tube in enumerate(TUBES):
        sites = pores(rng, 22)
        phase = rng.uniform(0, 2 * math.pi)
        ts = [k / RINGS for k in range(RINGS + 1)]
        outer = []
        for t in ts:
            c, (T, N, B) = centre(tube, t), frame(tube, t)
            outer.append([c + wall(tube, t, th, sites, phase) * (math.cos(th) * N + math.sin(th) * B)
                          for th in (2 * math.pi * j / SIDES for j in range(SIDES))])
        grid(outer, lambda k: centre(tube, ts[k]), True)
        # base cap, closing the stalk bottom
        c0 = centre(tube, 0.0)
        for j in range(SIDES):
            add((c0, outer[0][(j + 1) % SIDES], outer[0][j]), c0 + frame(tube, 0.0)[0] * 50.0, True)
        # rim lip: outer rim ring to a slightly raised, rounded lip, then the inner rim ring
        T, N, B = frame(tube, 1.0)
        c1, r1 = centre(tube, 1.0), radius(tube, 1.0)
        wall_t = 7.0
        ring = lambda r, dz: [c1 + T * dz + r * (math.cos(th) * N + math.sin(th) * B)
                              for th in (2 * math.pi * j / SIDES for j in range(SIDES))]
        lip = [outer[-1], ring(r1 - 1.0, 4.0), ring(r1 - wall_t + 1.0, 4.0), ring(r1 - wall_t, 0.0)]
        grid(lip, lambda k: c1 - T * 40.0, True)
        # inner wall dropping into the cavity, tapering a little, then the cavity floor
        depth = 0.30
        inner = [lip[-1]]
        for k in range(1, 8):
            t = 1.0 - depth * k / 7.0
            c, (Ti, Ni, Bi) = centre(tube, t), frame(tube, t)
            inner.append([c + (radius(tube, t) - wall_t - 1.5 * k)
                          * (math.cos(th) * Ni + math.sin(th) * Bi) for th in (2 * math.pi * j / SIDES for j in range(SIDES))])
        grid(inner, lambda k: centre(tube, 1.0 - depth * k / 7.0), False)
        cf = centre(tube, 1.0 - depth)
        for j in range(SIDES):
            add((cf, inner[-1][j], inner[-1][(j + 1) % SIDES]), cf - frame(tube, 1.0 - depth)[0] * 50.0, True)

    faces = [bd.Face(bd.Wire.make_polygon([bd.Vector(*p) for p in t], close=True)) for t in tris]
    return [Solid(bd.Compound(faces), BODY, shading="smooth")]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts = solids()
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 0.5, f"base on Y=0, lowest point {lo[1]:.2f} mm")
    expect(abs(hi[1] - HEIGHT_MM) < 20.0, f"about 40 cm tall: {hi[1]:.0f} mm")
    expect(abs((hi[0] + lo[0]) / 2) < 80.0, "centred on X")
    expect(abs((hi[2] + lo[2]) / 2) < 50.0, "centred on Z")
    expect(hi[0] - lo[0] < 700.0, f"a small sponge, under 70 cm wide: {hi[0] - lo[0]:.0f} mm")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "VaseSponge")
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("VaseSponge")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Vase sponge: a static, rigid 40 cm cluster of three lavender tapering tubes joined at the base, "
                   "each flaring to an open hollow rim, with surface ridges and pores, smooth-shaded. Sits on the "
                   "floor at Y=0, centred on the origin. No script.",
        "tags": ["vase sponge", "sponge", "tube", "organic", "seabed", "hard ground", "rigid"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(hi[1]),
        "mount": "sits on the floor at Y=0, centred on the origin",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's two views (front, side), a three-quarter and one from above into the rims."""
    cams = [
        {"name": "concept_primary", "pos": [0.0, 0.22, 1.6], "look_at": [0.0, 0.21, 0.0], "ortho": 0.75},
        {"name": "concept_side", "pos": [1.6, 0.22, 0.0], "look_at": [0.0, 0.21, 0.0], "ortho": 0.75},
        {"name": "three_quarter", "pos": [0.5, 0.55, 0.6], "look_at": [0.0, 0.2, 0.0], "fov": 40.0},
        {"name": "top", "pos": [0.0, 0.9, 0.3], "look_at": [0.0, 0.2, 0.0], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
