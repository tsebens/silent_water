"""Glass sponge (organics): a rigid 50 cm lattice vase of thin ribs and rings, with a tuft of glassy base fibres.

Concept #1250: assets/models/organics/glass_sponge/concept/. Rigid: no skeleton, script or behaviour. Frame (organics,
asset_process.md section 1): Y up, base on Y=0, centred on X/Z, front toward +Z.

A lathe profile (widest at about 40% of the height, narrowing to a neck, flaring to an open rim) is sampled at RINGS
rings by arc length. RIBS vertical ribs run through the ring crossings, so ribs and rings meet at shared points. Every
strut is a three-sided tube, smooth-shaded. An open lattice (three small rings and spokes) fills the lip. Fibres curve
out from the base ring and down to the floor. White above, pale blue-grey below: the nearest existing roles
(glass_sponge_top, glass_sponge_base; pale fish_white and fish_silver, low-relief porous dappling).
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "glass_sponge", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
HEIGHT_MM = 500.0
RIBS, RINGS = 20, 25
ROD_MM = 1.9                    # circumradius of a rib or ring tube
FIBRES = 18
SEED = 17
TOP, BASE = "glass_sponge_top", "glass_sponge_base"
WHITE_ABOVE = 0.45              # fraction of the height above which struts are white

# (radius, height) control points of the wall, base to rim, in mm
PROFILE = [(42, 22), (52, 60), (85, 140), (108, 210), (110, 255), (98, 320), (74, 395), (62, 440), (68, 475),
           (82, 497)]


def spline(pts: list[tuple], samples: int = 400) -> np.ndarray:
    p = np.array(pts, dtype=float)
    p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    out = []
    for i in range(1, len(p) - 2):
        p0, p1, p2, p3 = p[i - 1], p[i], p[i + 1], p[i + 2]
        for t in np.linspace(0, 1, samples // (len(p) - 3), endpoint=False):
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    out.append(p[-2])
    return np.array(out)


def ring_profile() -> np.ndarray:
    """(RINGS, 2) of (radius, height), equal arc length along the wall."""
    c = spline(PROFILE)
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(c, axis=0), axis=1))])
    t = np.linspace(0, s[-1], RINGS)
    return np.stack([np.interp(t, s, c[:, 0]), np.interp(t, s, c[:, 1])], axis=1)


def oriented(tri: tuple, ref: np.ndarray) -> tuple:
    a, b, c = tri
    n = np.cross(b - a, c - a)
    return tri if np.dot(n, (a + b + c) / 3.0 - ref) > 0 else (a, c, b)


def tube(pts: list, ref_dir: np.ndarray, r: float, closed: bool = False, taper: float = 1.0) -> list[tuple]:
    """A three-sided tube along a polyline. `ref_dir` picks the cross-section's orientation (not parallel to the path).
    With taper < 1 the radius shrinks linearly to taper * r at the last point."""
    pts = [np.asarray(p, dtype=float) for p in pts]
    n = len(pts)
    rings = []
    for i, p in enumerate(pts):
        if closed:
            T = pts[(i + 1) % n] - pts[i - 1]
        else:
            T = pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]
        T = T / np.linalg.norm(T)
        N = np.cross(T, ref_dir)
        N = N / np.linalg.norm(N)
        B = np.cross(T, N)
        rr = r * (1.0 + (taper - 1.0) * i / (n - 1))
        rings.append((p, [p + rr * (math.cos(2 * math.pi * k / 3) * N + math.sin(2 * math.pi * k / 3) * B)
                          for k in range(3)]))
    tris = []
    for i in range(n if closed else n - 1):
        j = (i + 1) % n
        for k in range(3):
            k2 = (k + 1) % 3
            a, b, c, d = rings[i][1][k], rings[j][1][k], rings[j][1][k2], rings[i][1][k2]
            ref = (rings[i][0] + rings[j][0]) / 2
            tris.append(oriented((a, b, c), ref))
            tris.append(oriented((a, c, d), ref))
    if not closed:
        for idx in (0, n - 1):
            c0, ring = rings[idx]
            tris.append(oriented(tuple(ring), c0 + (c0 - rings[1 if idx == 0 else n - 2][0])))
    return tris


def polar(r: float, y: float, a: float) -> np.ndarray:
    return np.array([r * math.cos(a), y, r * math.sin(a)])


def struts() -> list[tuple[list, str]]:
    """Every triangle list with its role."""
    prof = ring_profile()
    angs = [2 * math.pi * j / RIBS for j in range(RIBS)]
    up = np.array([0.0, 1.0, 0.0])
    out = []

    def role(y: float) -> str:
        return TOP if y >= WHITE_ABOVE * HEIGHT_MM else BASE

    for k, (r, y) in enumerate(prof):                      # rings
        out.append((tube([polar(r, y, a) for a in angs], up, ROD_MM, closed=True), role(y)))
    for a in angs:                                         # ribs, split into role runs
        col = [polar(r, y, a) for r, y in prof]
        tang = np.array([-math.sin(a), 0.0, math.cos(a)])
        lo = [p for p in col if role(p[1]) == BASE]
        hi = [p for p in col if role(p[1]) == TOP]
        lo.append(hi[0])
        out.append((tube(lo, tang, ROD_MM), BASE))
        out.append((tube(hi, tang, ROD_MM), TOP))
    r_rim, y_rim = prof[-1]                                # the lip lattice
    hub = 0.2 * r_rim
    for f in (0.72, 0.46):
        out.append((tube([polar(f * r_rim, y_rim - 3.0, a) for a in angs], up, ROD_MM * 0.8, closed=True), TOP))
    out.append((tube([polar(hub, y_rim - 6.0, a) for a in angs], up, ROD_MM * 0.8, closed=True), TOP))
    for a in angs:
        spoke = [polar(r_rim, y_rim, a), polar(0.72 * r_rim, y_rim - 3.0, a), polar(0.46 * r_rim, y_rim - 3.0, a),
                 polar(hub, y_rim - 6.0, a)]
        out.append((tube(spoke, up, ROD_MM * 0.8), TOP))
    rng = np.random.default_rng(SEED)                      # the base fibres
    for i in range(FIBRES):
        a = 2 * math.pi * i / FIBRES + rng.uniform(-0.1, 0.1)
        r0, y0 = prof[0]
        reach = rng.uniform(80.0, 135.0)
        pts = []
        for s in np.linspace(0.0, 1.0, 5):
            rr = r0 * 0.9 + (reach - r0 * 0.9) * s
            y = max(ROD_MM + 0.5, y0 * (1 - s) ** 1.4 + 22.0 * math.sin(math.pi * s) * (1 - s) - 2.0 * s)
            pts.append(polar(rr, y, a + 0.25 * s * rng.choice([-1, 1])))
        out.append((tube(pts, up, ROD_MM * 0.7, taper=0.35), BASE))
    return out


def solids() -> list[Solid]:
    by_role: dict[str, list] = {TOP: [], BASE: []}
    for tris, r in struts():
        for t in tris:
            by_role[r].append(bd.Face(bd.Wire.make_polygon([bd.Vector(*p) for p in t], close=True)))
    return [Solid(bd.Compound(fs), r, shading="smooth") for r, fs in by_role.items()]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts = solids()
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 3.0, f"base on Y=0, lowest point {lo[1]:.2f} mm")
    expect(abs(hi[1] - HEIGHT_MM) < 30.0, f"about 50 cm tall: {hi[1]:.0f} mm")
    expect(abs((hi[0] + lo[0]) / 2) < 15.0 and abs((hi[2] + lo[2]) / 2) < 15.0, "centred on X/Z")
    expect(200.0 < hi[0] - lo[0] < 320.0 and 200.0 < hi[2] - lo[2] < 320.0,
           f"a vase 20 to 32 cm across: {hi[0] - lo[0]:.0f} x {hi[2] - lo[2]:.0f} mm")
    prof = ring_profile()
    widest = prof[int(np.argmax(prof[:, 0])), 1]
    expect(0.3 * HEIGHT_MM < widest < 0.5 * HEIGHT_MM, f"widest at {widest / HEIGHT_MM:.0%} of the height")
    expect(prof[-1, 0] < prof[:, 0].max() and prof[-1, 0] > prof[-3, 0], "the rim flares out of the neck")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "GlassSponge")
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("GlassSponge")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Glass sponge: a static, rigid 50 cm lattice vase of thin ribs and rings, widest at about 40% "
                   "of its height, narrowing to a flared open rim with a lattice lip and a tuft of fine fibres at "
                   "the base; white above, pale blue-grey below, smooth-shaded. Sits on the floor at Y=0, centred "
                   "on X/Z, front toward +Z. No script.",
        "tags": ["glass sponge", "sponge", "lattice", "vase", "organic", "seabed", "rigid", "deep"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(hi[1]),
        "mount": "sits on the floor at Y=0, centred on X/Z, front toward +Z",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's two views (three-quarter, side), and a top view into the rim."""
    cams = [
        {"name": "concept_primary", "pos": [0.0, 0.4, 0.85], "look_at": [0.0, 0.25, 0.0], "fov": 40.0},
        {"name": "concept_side", "pos": [2.0, 0.25, 0.0], "look_at": [0.0, 0.25, 0.0], "ortho": 0.6},
        {"name": "concept_top", "pos": [0.0, 2.0, 0.0001], "look_at": [0.0, 0.0, 0.0], "ortho": 0.35},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
