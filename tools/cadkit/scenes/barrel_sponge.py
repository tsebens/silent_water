"""Barrel sponge (organics): a rigid, thick-walled barrel about 1 m tall with a deep central cavity and a lumpy rim.

Concept #1240: assets/models/organics/barrel_sponge/concept/. Rigid: no skeleton, script or behaviour. Frame (organics,
asset_process.md section 1): Y up, base on Y=0, centred on X/Z, front toward +Z (the barrel is nearly round, so the
front is only the view the review cameras use).

One surface of revolution, bumped: a squat rounded profile (narrow foot, widest a little above the middle, a slightly
tucked wide rim). The outer wall carries rough vertical ridges, faint horizontal ridges and seeded lumps. The rim is a
rounded lip whose height wanders round the circle; inside, a thick wall drops into a deep cavity closed by a floor.
Two palette roles: creature_shell (reddish brown, the creature_rust swatch) for the body and organic_umber for the
darker base band. Smooth-shaded open shells of triangles.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "barrel_sponge", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
HEIGHT_MM = 1000.0
BODY, BASE = "creature_shell", "organic_umber"
SIDES, RINGS = 48, 36
SEED = 27
FOOT_R, BELLY_R, RIM_R = 340.0, 440.0, 410.0
WALL = 135.0          # rim wall thickness
CAVITY_DEPTH = 0.72   # of the height
BASE_BAND = 0.16      # of the height, in the darker role


def profile(t: float) -> float:
    """Base outer radius at height fraction t: a narrow foot swelling to the belly near t=0.5, easing to the rim."""
    foot = FOOT_R + (BELLY_R - FOOT_R) * math.sin(min(t / 0.5, 1.0) * math.pi / 2) ** 1.3
    if t > 0.5:
        foot = BELLY_R + (RIM_R - BELLY_R) * ((t - 0.5) / 0.5) ** 1.6
    return foot


def make_lumps(rng) -> list[tuple[int, float, float, float, float]]:
    """Seeded lumps as (angular frequency, height frequency, phase_a, phase_t, amplitude in mm)."""
    return [(int(rng.integers(3, 14)), rng.uniform(2.0, 9.0), rng.uniform(0, 6.28), rng.uniform(0, 6.28),
             rng.uniform(5.0, 14.0)) for _ in range(9)]


def wall(t: float, th: float, lumps, phase: float) -> float:
    """Outer radius at (t, angle): profile, rough vertical ridges, faint horizontal ridges and lumps."""
    r = profile(t)
    r *= 1.0 + 0.032 * math.cos(9 * th + phase) * (1.0 - 0.3 * t) + 0.02 * math.cos(17 * th + 2 * phase)
    r *= 1.0 + 0.012 * math.cos(2 * math.pi * 5.5 * t + 3 * th)
    for fa, ft, pa, pt, amp in lumps:
        r += amp * math.sin(fa * th + pa + 0.7 * math.sin(ft * t)) * math.sin(ft * t + pt)
    return r * min(1.0, 0.72 + 2.0 * t)  # the foot closes in toward the ground contact


def solids() -> list[Solid]:
    rng = np.random.default_rng(SEED)
    lumps = make_lumps(rng)
    phase = rng.uniform(0, 2 * math.pi)
    rim_phase = [(int(rng.integers(2, 7)), rng.uniform(0, 6.28), rng.uniform(25, 55)) for _ in range(3)]
    tris: dict[str, list[tuple]] = {BODY: [], BASE: []}
    H = HEIGHT_MM
    ths = [2 * math.pi * j / SIDES for j in range(SIDES)]

    def rim_drop(th: float) -> float:
        """How far the rim height wanders below the top at this angle (mm); never above 0."""
        return sum(a * (0.5 + 0.5 * math.sin(f * th + p)) for f, p, a in rim_phase) / 2.0

    def add(role, tri, ref, away=True):
        p = [np.array(v, dtype=float) for v in tri]
        q = np.cross(p[1] - p[0], p[2] - p[0])
        out = float(np.dot(q, (p[0] + p[1] + p[2]) / 3.0 - ref)) > 0
        tris[role].append(tuple(p) if out == away else (p[0], p[2], p[1]))

    def grid(rings, ref_of, away, role_of):
        for k in range(len(rings) - 1):
            for j in range(SIDES):
                j2 = (j + 1) % SIDES
                a, b, c, d = rings[k][j], rings[k + 1][j], rings[k + 1][j2], rings[k][j2]
                role = role_of(k)
                add(role, (a, b, c), ref_of(k), away)
                add(role, (a, c, d), ref_of(k), away)

    axis = lambda y: np.array([0.0, y, 0.0])
    # outer wall: height follows the wandering rim near the top so the lip stays attached
    ts = [k / RINGS for k in range(RINGS + 1)]
    outer = []
    for t in ts:
        ring = []
        for th in ths:
            y = H * t - (rim_drop(th) * t ** 6)
            ring.append(np.array([wall(t, th, lumps, phase) * math.cos(th), max(y, 0.0), wall(t, th, lumps, phase) * math.sin(th)]))
        outer.append(ring)
    grid(outer, lambda k: axis(H * ts[k]), True, lambda k: BASE if ts[k] < BASE_BAND else BODY)
    for j in range(SIDES):  # foot cap, closing the bottom
        add(BASE, (axis(0.0), outer[0][(j + 1) % SIDES], outer[0][j]), axis(60.0), True)
    # rim lip: outer rim -> rounded top -> inner rim
    top = outer[-1]
    r_in = [np.array([(np.hypot(p[0], p[2]) - WALL) * math.cos(th), p[1], (np.hypot(p[0], p[2]) - WALL) * math.sin(th)])
            for p, th in zip(top, ths)]
    def ring_at(p, th, wall_cut, dy, scale=1.0):
        r = (np.hypot(p[0], p[2]) - wall_cut) * scale
        return np.array([r * math.cos(th), p[1] + dy, r * math.sin(th)])

    crest_out = [ring_at(p, th, 0.0, 28.0, 0.985) for p, th in zip(top, ths)]
    crest_in = [ring_at(p, th, WALL * 0.9, 28.0) for p, th in zip(top, ths)]
    lip = [top, crest_out, crest_in, r_in]
    grid(lip, lambda k: axis(H - 40.0), True, lambda k: BODY)
    # inner wall dropping into the cavity, tapering, then the floor
    floor_y = H * (1.0 - CAVITY_DEPTH)
    inner = [r_in]
    steps = 10
    for k in range(1, steps + 1):
        f = k / steps
        ring = []
        for th, p in zip(ths, r_in):
            r0 = np.hypot(p[0], p[2])
            r = r0 * (1.0 - 0.28 * f) + 10.0 * math.sin(5 * th + 9 * f)
            y = p[1] + (floor_y - p[1]) * f
            ring.append(np.array([r * math.cos(th), y, r * math.sin(th)]))
        inner.append(ring)
    grid(inner, lambda k: axis(H - (H - floor_y) * k / steps), False, lambda k: BODY)
    for j in range(SIDES):
        add(BODY, (axis(floor_y), inner[-1][j], inner[-1][(j + 1) % SIDES]), axis(floor_y - 50.0), True)

    out = []
    for role, tl in tris.items():
        faces = [bd.Face(bd.Wire.make_polygon([bd.Vector(*p) for p in t], close=True)) for t in tl]
        out.append(Solid(bd.Compound(faces), role, shading="smooth"))
    return out


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts = solids()
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 0.5, f"base on Y=0, lowest point {lo[1]:.2f} mm")
    expect(abs(hi[1] - HEIGHT_MM) < 60.0, f"about 1 m tall: {hi[1]:.0f} mm")
    expect(abs((hi[0] + lo[0]) / 2) < 60.0, "centred on X")
    expect(abs((hi[2] + lo[2]) / 2) < 60.0, "centred on Z")
    expect(hi[0] - lo[0] < 1100.0 and hi[2] - lo[2] < 1100.0,
           f"squat, under 1.1 m wide: {hi[0] - lo[0]:.0f} x {hi[2] - lo[2]:.0f} mm")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "BarrelSponge")
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("BarrelSponge")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Barrel sponge: a static, rigid 1 m reddish-brown barrel with a thick lumpy wall, a deep open "
                   "central cavity and a wide wandering rim, rough ridges, darker base, smooth-shaded. Sits on the "
                   "floor at Y=0, centred on the origin. No script.",
        "tags": ["barrel sponge", "sponge", "barrel", "organic", "seabed", "reef", "hard ground", "rigid"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(hi[1]),
        "mount": "sits on the floor at Y=0, centred on the origin",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's two views (three-quarter from above into the cavity, side), front and top."""
    cams = [
        {"name": "concept_primary", "pos": [0.0, 1.3, 2.6], "look_at": [0.0, 0.45, 0.0], "fov": 38.0},
        {"name": "concept_side", "pos": [2.8, 0.5, 0.0], "look_at": [0.0, 0.5, 0.0], "ortho": 1.3},
        {"name": "three_quarter", "pos": [1.6, 1.4, 1.8], "look_at": [0.0, 0.45, 0.0], "fov": 40.0},
        {"name": "top", "pos": [0.0, 2.6, 0.5], "look_at": [0.0, 0.5, 0.0], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
