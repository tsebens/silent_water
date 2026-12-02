"""Pillar coral (organics): a 1.5 m colony of tall blunt finger columns rising from a lumpy tan base.

Concept #1234: assets/models/organics/pillar_coral/concept/. Rigid: no skeleton, script or behaviour. Frame (organics,
asset_process.md section 1): Y up, base on Y=0, centred on X/Z, front toward +Z.

The base is one polar shell with lobes spreading outward (open underneath: it sits on the floor). Twelve fingers are
placed by seeded rejection sampling, tallest centre-back, shorter toward the front and edges; each is a ten-sided tube
of horizontal rings with a slight lean and a hemispherical blunt tip. The fuzzy surface is a fine radial bump on every
vertex, smooth-shaded, not extra geometry. One tan role throughout (pillar_coral_body), the base in pillar_coral_base.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "pillar_coral", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
HEIGHT_MM = 1500.0              # tallest tip
FINGERS = 12
SIDES = 10                      # sides of every finger
RINGS = 7                       # rings up the shaft
SEED = 5
BUMP_MM = 2.5                   # the fuzz
BODY, BASE = "pillar_coral_body", "pillar_coral_base"


def bump(p: np.ndarray) -> np.ndarray:
    """A fine radial-ish bump, deterministic from position (smooth-shaded it reads as fuzz)."""
    return BUMP_MM * (math.sin(0.19 * p[0] + 1.3 * math.sin(0.11 * p[2])) * math.sin(0.23 * p[1] + 0.17 * p[2]))


def oriented(tri: tuple, ref: np.ndarray) -> tuple:
    a, b, c = tri
    n = np.cross(b - a, c - a)
    return tri if np.dot(n, (a + b + c) / 3.0 - ref) > 0 else (a, c, b)


def placements() -> list[dict]:
    rng = np.random.default_rng(SEED)
    out = [{"x": 0.0, "z": -70.0, "h": HEIGHT_MM}]
    tries = 0
    while len(out) < FINGERS and tries < 5000:
        tries += 1
        r = 270.0 * math.sqrt(rng.uniform(0.05, 1.0))
        a = rng.uniform(0, 2 * math.pi)
        x, z = r * math.cos(a), r * math.sin(a) * 0.85
        if any(math.hypot(x - o["x"], z - o["z"]) < 100.0 for o in out):
            continue
        d = math.hypot(x, (z + 70.0) * 1.2) / 300.0          # 0 at centre-back, ~1 at the edge; front counts double
        if z > 0:
            d += 0.25 * z / 250.0
        h = HEIGHT_MM * (0.93 - 0.55 * min(d, 1.0)) * rng.uniform(0.9, 1.05)
        out.append({"x": x, "z": z, "h": h})
    expect(len(out) == FINGERS, f"placed {len(out)} of {FINGERS} fingers")
    for f in out:
        ang = math.atan2(f["z"] + 70.0, f["x"])
        lean = 25.0 + 35.0 * rng.random()
        f["lean"] = np.array([lean * math.cos(ang), lean * math.sin(ang)]) if f["h"] < HEIGHT_MM else np.zeros(2)
        f["r"] = 48.0 + 0.017 * f["h"]
    return out


def finger(f: dict) -> list[tuple]:
    r0, h = f["r"], f["h"]
    rings = []
    shaft = h - r0
    for k in range(RINGS):
        s = k / (RINGS - 1)
        y = -20.0 + (shaft + 20.0) * s if k else 25.0
        c = np.array([f["x"] + f["lean"][0] * s * s, y, f["z"] + f["lean"][1] * s * s])
        r = r0 * (1.0 - 0.07 * s) * (1.35 - 0.35 * min(1.0, k / 1.5) if k < 2 else 1.0)
        rings.append((c, r))
    c_top, r_top = rings[-1]
    for ang in (30.0, 60.0):
        a = math.radians(ang)
        rings.append((c_top + np.array([0.0, r_top * math.sin(a), 0.0]), r_top * math.cos(a)))
    apex = c_top + np.array([0.0, r_top, 0.0])
    ring_pts = []
    for c, r in rings:
        ring_pts.append([c + r * np.array([math.cos(2 * math.pi * j / SIDES), 0.0, math.sin(2 * math.pi * j / SIDES)])
                         for j in range(SIDES)])
    tris = []
    for k in range(len(ring_pts) - 1):
        ref = rings[k][0]
        for j in range(SIDES):
            j2 = (j + 1) % SIDES
            a, b, c, d = ring_pts[k][j], ring_pts[k + 1][j], ring_pts[k + 1][j2], ring_pts[k][j2]
            tris.append(oriented((a, b, c), ref))
            tris.append(oriented((a, c, d), ref))
    for j in range(SIDES):
        tris.append(oriented((ring_pts[-1][j], apex, ring_pts[-1][(j + 1) % SIDES]), rings[-1][0]))
    return tris


def base_shell() -> list[tuple]:
    """A lumpy dome of lobes, spreading to about 0.8 m across, open underneath."""
    n, rings = 32, 8
    rng = np.random.default_rng(SEED + 1)
    ph = rng.uniform(0, 2 * math.pi, 3)

    def radius(th: float) -> float:
        lobes = 0.28 * math.sin(3 * th + ph[0]) + 0.14 * math.sin(5 * th + ph[1]) + 0.05 * math.sin(7 * th + ph[2])
        return 360.0 * (1.0 + lobes) * (0.9 if math.sin(th) > 0.3 else 1.0)

    grid = []
    for i in range(rings + 1):
        t = i / rings
        row = []
        for j in range(n):
            th = 2 * math.pi * j / n
            rr = radius(th) * t
            y = 150.0 * math.sqrt(max(0.0, 1.0 - t ** 3)) * (1.0 + 0.12 * math.sin(4 * th + ph[0] + 6 * t))
            row.append(np.array([rr * math.cos(th), y, rr * math.sin(th) * 0.9]))
        grid.append(row)
    tris = []
    ref = np.array([0.0, -300.0, 0.0])
    for i in range(rings):
        for j in range(n):
            j2 = (j + 1) % n
            a, b, c, d = grid[i][j], grid[i + 1][j], grid[i + 1][j2], grid[i][j2]
            if i == 0:
                tris.append(oriented((a, b, c), ref))
            else:
                tris.append(oriented((a, b, c), ref))
                tris.append(oriented((a, c, d), ref))
    return tris


def faces(tris: list[tuple]) -> list[bd.Face]:
    out = []
    for t in tris:
        pts = []
        for p in t:
            fuzz = bump(p) if p[1] > 0.0 else 0.0           # the floor line stays put
            pts.append(np.array([p[0] + fuzz, max(p[1], 0.0), p[2] + fuzz]))
        out.append(bd.Face(bd.Wire.make_polygon([bd.Vector(*p) for p in pts], close=True)))
    return out


def solids() -> list[Solid]:
    fs = placements()
    body = [t for f in fs for t in finger(f)]
    return [Solid(bd.Compound(faces(body)), BODY, shading="smooth"),
            Solid(bd.Compound(faces(base_shell())), BASE, shading="smooth")]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts = solids()
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 0.5, f"base on Y=0, lowest point {lo[1]:.2f} mm")
    expect(abs(hi[1] - HEIGHT_MM) < 120.0, f"about 1.5 m tall: {hi[1]:.0f} mm")
    expect(abs((hi[0] + lo[0]) / 2) < 80.0 and abs((hi[2] + lo[2]) / 2) < 80.0, "centred on X/Z")
    expect(600.0 < hi[0] - lo[0] < 1000.0 and 500.0 < hi[2] - lo[2] < 1000.0,
           f"a colony 0.6 to 1 m across: {hi[0] - lo[0]:.0f} x {hi[2] - lo[2]:.0f} mm")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "PillarCoral")
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("PillarCoral")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Pillar coral: a static, rigid 1.5 m colony of about a dozen tall blunt tan finger columns of "
                   "varied height rising from a lumpy base, smooth-shaded. Sits on the floor at Y=0, centred on X/Z, "
                   "front toward +Z. No script.",
        "tags": ["pillar coral", "coral", "reef", "organic", "seabed", "rigid", "columns"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(hi[1]),
        "mount": "sits on the floor at Y=0, centred on X/Z, front toward +Z",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's two views (three-quarter, side)."""
    cams = [
        {"name": "concept_primary", "pos": [0.0, 1.0, 2.2], "look_at": [0.0, 0.7, 0.0], "fov": 40.0},
        {"name": "concept_side", "pos": [3.0, 0.75, 0.0], "look_at": [0.0, 0.75, 0.0], "ortho": 1.7},
        {"name": "concept_top", "pos": [0.0, 3.0, 0.0001], "look_at": [0.0, 0.0, 0.0], "ortho": 0.7},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
