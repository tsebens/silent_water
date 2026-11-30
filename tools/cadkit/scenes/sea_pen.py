"""Sea pen (organics): a 40 cm pennatulacean, a bulb-like stalk base, one plump upright quill and two rows of fleshy leaves
either side, pale orange.

Concept #1247: assets/models/organics/sea_pen/concept/. Rigid: no skeleton, script or behaviour (the rig arc adds that).
Frame (organics, asset_process.md section 1): Y up, base on Y=0, centred on X/Z, front toward +Z.

The bulb and stalk are one lathed shell (umber below, ochre on the stalk); the quill is a flattened tube ending in a
rounded tip. Leaves come in pairs up the quill, each pair a front and a back row on each side; every leaf is its own
Solid (a thin blade, broad along the quill, curling up at the tip) so the rig can weight them in rows. Leaves are
longest around mid-height and shortest at either end. Every piece is an open shell of triangles, smooth-shaded.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "sea_pen", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
HEIGHT_MM = 400.0
BODY, BULB = "organic_ochre", "organic_umber"           # existing organic roles; no new swatch
QUILL_Y0, QUILL_Y1 = 95.0, 395.0
PAIRS = 11                       # leaf stations up the quill; four leaves per station (two rows, two sides)
LEAF_U, LEAF_V = 4, 8            # leaf grid: along the length, around the section


def unit(v: np.ndarray) -> np.ndarray:
    return v / np.linalg.norm(v)


def oriented(t: tuple, ref: np.ndarray) -> tuple:
    q = np.cross(t[1] - t[0], t[2] - t[0])
    return t if np.dot(q, (t[0] + t[1] + t[2]) / 3.0 - ref) > 0 else (t[0], t[2], t[1])


def strip(rings: list[list[np.ndarray]], centres: list[np.ndarray], out: list) -> None:
    """Triangles between consecutive closed rings, each wound away from its ring's centre."""
    n = len(rings[0])
    for i in range(len(rings) - 1):
        for j in range(n):
            j2 = (j + 1) % n
            c = (centres[i] + centres[i + 1]) / 2.0
            for t in ((rings[i][j], rings[i + 1][j], rings[i + 1][j2]), (rings[i][j], rings[i + 1][j2], rings[i][j2])):
                if np.linalg.norm(np.cross(t[1] - t[0], t[2] - t[0])) > 1e-9:
                    out.append(oriented(t, c))


def cap(ring: list[np.ndarray], centre: np.ndarray, apex: np.ndarray, out: list) -> None:
    n = len(ring)
    for j in range(n):
        out.append(oriented((ring[j], ring[(j + 1) % n], apex), centre))


def lathe(profile: list[tuple[float, float]], sides: int, out_by_y: list) -> None:
    """Profile of (radius, y) from the base up; out_by_y gets (y_mid, triangle) so the caller can colour by height."""
    rings, centres = [], []
    for r, y in profile:
        rings.append([np.array([r * math.sin(2 * math.pi * j / sides), y, r * math.cos(2 * math.pi * j / sides)])
                      for j in range(sides)])
        centres.append(np.array([0.0, y, 0.0]))
    tmp: list = []
    strip(rings, centres, tmp)
    for t in tmp:
        out_by_y.append(((t[0][1] + t[1][1] + t[2][1]) / 3.0, t))


def quill(body: list) -> None:
    """A plump flattened tube: wider side to side than front to back, tapering to a rounded tip."""
    sides, segs = 12, 14
    rings, centres = [], []
    for i in range(segs + 1):
        t = i / segs
        y = QUILL_Y0 - 12.0 + (QUILL_Y1 - QUILL_Y0 + 12.0) * t
        swell = math.sin(math.pi * min(1.0, 0.18 + 0.82 * t) ** 0.9) ** 0.45
        taper = 1.0 - 0.55 * t ** 2.2
        rx = 8.0 + 15.0 * swell * taper
        rz = 6.0 + 10.0 * swell * taper
        rings.append([np.array([rx * math.sin(2 * math.pi * j / sides), y, rz * math.cos(2 * math.pi * j / sides)])
                      for j in range(sides)])
        centres.append(np.array([0.0, y, 0.0]))
    strip(rings, centres, body)
    cap(rings[-1], centres[-1], np.array([0.0, QUILL_Y1 + 10.0, 0.0]), body)


def leaf(base: np.ndarray, d: np.ndarray, wide: np.ndarray, length: float, half_w: float, thick: float,
         body: list) -> None:
    """A fleshy blade from `base` along `d`, broad along `wide`, with a gentle upward curl; a rounded tip."""
    thin = unit(np.cross(wide, d))
    up = np.array([0.0, 1.0, 0.0])
    rings, centres = [], []
    for i in range(LEAF_U + 1):
        t = i / LEAF_U
        c = base + d * length * t + up * length * 0.16 * t * t
        prof = math.sin(math.pi * (0.12 + 0.8 * t)) ** 0.7 if t < 1.0 else 0.0
        w, th = half_w * (0.35 + 0.65 * prof), thick * (0.4 + 0.6 * prof)
        rings.append([c + wide * w * math.cos(2 * math.pi * j / LEAF_V) + thin * th * math.sin(2 * math.pi * j / LEAF_V)
                      for j in range(LEAF_V)])
        centres.append(c)
    strip(rings, centres, body)
    tip = centres[-1] + (centres[-1] - centres[-2]) * 0.45
    cap(rings[-1], centres[-1], tip, body)
    cap(rings[0], centres[0], base - d * 2.0, body)


def faces(tris: list[tuple]) -> list[bd.Face]:
    return [bd.Face(bd.Wire.make_polygon([bd.Vector(*p) for p in t], close=True)) for t in tris]


def solids() -> list[Solid]:
    # bulb: round at the base on Y=0, narrowing to a stalk that runs into the quill
    prof = [(0.0, 0.0), (22.0, 1.0), (36.0, 14.0), (42.0, 34.0), (36.0, 58.0), (20.0, 76.0), (10.0, 90.0),
            (9.0, QUILL_Y0 + 5.0)]
    shell: list = []
    lathe(prof, 14, shell)
    bulb = [t for y, t in shell if y < 62.0]
    stalk = [t for y, t in shell if y >= 62.0]
    body: list[tuple] = stalk
    quill(body)
    parts = [Solid(bd.Compound(faces(bulb)), BULB, shading="smooth"), Solid(bd.Compound(faces(body)), BODY, shading="smooth")]
    for k in range(PAIRS):
        t = (k + 0.5) / PAIRS
        y = QUILL_Y0 + 20.0 + (QUILL_Y1 - QUILL_Y0 - 35.0) * t
        length = 30.0 + 105.0 * math.sin(math.pi * min(1.0, 0.08 + 0.75 * t ** 0.75)) ** 0.9
        half_w = 13.0 + 6.0 * math.sin(math.pi * (0.1 + 0.8 * t))
        rise = 0.35 - 0.1 * t           # leaves hang flatter low down, sweep up near the tip
        for side in (1.0, -1.0):
            for row, zoff in ((0, 0.28), (1, -0.28)):
                stagger = 0.5 * (PAIRS ** -1) * (QUILL_Y1 - QUILL_Y0) * row * 0.5
                d = unit(np.array([side, rise, zoff]))
                wide = unit(np.cross(np.array([0.0, 0.0, 1.0]), d) * side)
                base = np.array([side * 10.0, y + stagger, zoff * 12.0])
                lf: list[tuple] = []
                leaf(base, d, wide, length, half_w, 5.5, lf)
                parts.append(Solid(bd.Compound(faces(lf)), BODY, shading="smooth"))
    return parts


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts = solids()
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 1.0, f"base on Y=0, lowest point {lo[1]:.2f} mm")
    expect(380.0 < hi[1] < 440.0, f"about 40 cm tall: {hi[1]:.0f} mm")
    w, dp = hi[0] - lo[0], hi[2] - lo[2]
    expect(150.0 < w < 340.0, f"leaves spread to either side of the quill: {w:.0f} mm")
    expect(dp < w, f"flatter front to back than side to side: {dp:.0f} x {w:.0f} mm")
    expect(abs((hi[0] + lo[0]) / 2) < 20.0 and abs((hi[2] + lo[2]) / 2) < 20.0, "centred on X and Z")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "SeaPen")
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("SeaPen")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Sea pen: a static, rigid 40 cm pennatulacean, a bulb-like stalk base, one plump upright quill and two "
                   "rows of fleshy leaves either side, pale orange, smooth-shaded. Leaves are separate parts for rigging. "
                   "Base on Y=0, centred on X/Z, front toward +Z. No script.",
        "tags": ["sea pen", "pennatulacean", "octocoral", "organic", "seabed", "rigid", "soft bottom"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(w), round(dp)],
        "stand_out_mm": round(hi[1]),
        "mount": "sits on the floor at Y=0, centred on X/Z",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's front and side views, and a three-quarter."""
    cams = [
        {"name": "concept_primary", "pos": [0.0, 0.2, 1.1], "look_at": [0.0, 0.2, 0.0], "fov": 40.0},
        {"name": "concept_side", "pos": [1.1, 0.2, 0.0], "look_at": [0.0, 0.2, 0.0], "fov": 40.0},
        {"name": "three_quarter", "pos": [0.7, 0.35, 0.8], "look_at": [0.0, 0.2, 0.0], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
