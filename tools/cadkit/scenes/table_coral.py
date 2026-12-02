"""Table coral (organics): a 1.2 m wide flat plate of fine branching coral on a short central stalk.

Concept #1233: assets/models/organics/table_coral/concept/. Rigid: no skeleton, script or behaviour. Frame (organics,
asset_process.md section 1): Y up, base on Y=0, centred on X/Z, front toward +Z.

One closed surface of revolution: a stalk that flares into the underside of a thin plate, round the rim, and back across
the top to the centre. The rim is wavy (a few summed sines of the angle). The top carries fine radial ridges that
branch outward (a stripe field whose count and phase drift with radius), standing in for the interlaced branchlets.
Plate and stalk are ochre; the rim and the outer band of the top are cream. Smooth-shaded, 96 sides.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "table_coral", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
SPAN_MM = 1200.0                # across the plate
SIDES = 96                      # vertices round every ring
BODY, RIM = "table_coral_body", "table_coral_rim"
RELIEF_MM = 12.0                 # height of the ridges on the top
# profile rings from the stalk foot, up the stalk, out under the plate, round the rim and back to the centre:
# (radius mm, height mm, how much the wavy rim shows here 0..1, ridges 0..1, cream)
PROFILE = [
    (70, 0, 0.0, 0, 0), (64, 30, 0.0, 0, 0), (54, 80, 0.0, 0, 0), (50, 120, 0.0, 0, 0), (58, 150, 0.05, 0, 0),
    (90, 175, 0.1, 0, 0), (170, 200, 0.25, 0, 0), (280, 225, 0.45, 0, 0), (390, 244, 0.65, 0, 0),
    (490, 258, 0.82, 0, 0), (550, 266, 0.92, 0, 0), (586, 271, 0.98, 0, 1), (600, 275, 1.0, 0, 1),
    (598, 281, 1.0, 0, 1), (580, 285, 0.97, 0.4, 1), (545, 287, 0.91, 0.8, 1), (500, 287, 0.83, 1, 0),
    (440, 286, 0.73, 1, 0), (380, 284, 0.63, 1, 0), (320, 282, 0.53, 1, 0), (260, 280, 0.43, 1, 0),
    (200, 277, 0.33, 1, 0), (150, 274, 0.25, 1, 0), (100, 271, 0.16, 0.8, 0), (60, 268, 0.1, 0.5, 0),
    (25, 266, 0.04, 0.2, 0),
]


def rim_scale(th: np.ndarray) -> np.ndarray:
    """Radius of the rim relative to nominal, a lobed outline."""
    return 1.0 + 0.035 * np.sin(5 * th + 0.6) + 0.025 * np.sin(8 * th + 2.0) + 0.015 * np.sin(13 * th + 1.0)


def ridges(r: float, th: np.ndarray) -> np.ndarray:
    """Fine radial branching ridges in [0, 1]: stripe count grows with radius, phase wanders so stripes fork."""
    a = np.sin(26 * th + 2.5 * np.sin(r / 70.0) + 1.5 * np.sin(3 * th))
    b = np.sin(37 * th + 3.0 * np.sin(r / 90.0 + 1.0) + 2.0)
    return np.clip(0.5 + 0.35 * a + 0.25 * b, 0.0, 1.0)


def mesh() -> tuple[np.ndarray, list[tuple[int, int, int]], list[bool]]:
    th = 2 * math.pi * np.arange(SIDES) / SIDES
    k = rim_scale(th)
    pts = [np.array([0.0, 0.0, 0.0])]
    for r, y, w, rid, _ in PROFILE:
        rr = r * (1 + (k - 1) * w)
        h = y + RELIEF_MM * rid * ridges(r, th)
        for j in range(SIDES):
            pts.append(np.array([rr[j] * math.sin(th[j]), h[j], rr[j] * math.cos(th[j])]))
    top = len(pts)
    pts.append(np.array([0.0, PROFILE[-1][1] + 1.0, 0.0]))
    n = len(PROFILE)
    ring = lambda i, j: 1 + i * SIDES + (j % SIDES)
    tris, cream = [], []
    for j in range(SIDES):
        tris.append((0, ring(0, j + 1), ring(0, j)))
        cream.append(False)
    for i in range(n - 1):
        c = bool(PROFILE[i][4] and PROFILE[i + 1][4])
        for j in range(SIDES):
            tris.append((ring(i, j), ring(i, j + 1), ring(i + 1, j + 1)))
            tris.append((ring(i, j), ring(i + 1, j + 1), ring(i + 1, j)))
            cream += [c, c]
    for j in range(SIDES):
        tris.append((ring(n - 1, j), ring(n - 1, j + 1), top))
        cream.append(False)
    p = np.array(pts)
    vol = sum(np.dot(p[a], np.cross(p[b], p[c])) for a, b, c in tris)
    if vol < 0:
        tris = [(a, c, b) for a, b, c in tris]
    return p, tris, cream


def solids() -> list[Solid]:
    p, tris, cream = mesh()
    lo, hi = p.min(axis=0), p.max(axis=0)
    p[:, 0] -= (lo[0] + hi[0]) / 2
    p[:, 2] -= (lo[2] + hi[2]) / 2
    groups: dict[bool, list] = {False: [], True: []}
    for t, c in zip(tris, cream):
        groups[c].append(bd.Face(bd.Wire.make_polygon([bd.Vector(*p[k]) for k in t], close=True)))
    return [Solid(bd.Compound(groups[False]), BODY, shading="smooth"),
            Solid(bd.Compound(groups[True]), RIM, shading="smooth")]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts = solids()
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 0.5, f"base on Y=0, lowest point {lo[1]:.2f} mm")
    expect(abs((hi[0] - lo[0]) - SPAN_MM) < 80.0 and abs((hi[2] - lo[2]) - SPAN_MM) < 80.0,
           f"about 1.2 m across: {hi[0] - lo[0]:.0f} x {hi[2] - lo[2]:.0f} mm")
    expect(abs((hi[0] + lo[0]) / 2) < 10.0 and abs((hi[2] + lo[2]) / 2) < 10.0, "centred on X/Z")
    expect(240.0 < hi[1] < 340.0, f"a flat table on a short stalk: {hi[1]:.0f} mm")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "TableCoral")
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("TableCoral")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Table coral: a static, rigid 1.2 m wide flat plate of fine radial branching ridges on a short "
                   "central stalk, tan with a cream rim, smooth-shaded. Sits on the floor at Y=0, centred on X/Z, "
                   "front toward +Z. No script.",
        "tags": ["table coral", "coral", "reef", "organic", "seabed", "rigid", "plate"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(hi[1]),
        "mount": "sits on the floor at Y=0, centred on X/Z, front toward +Z",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's two views (three-quarter from above, side) and the top."""
    cams = [
        {"name": "concept_primary", "pos": [0.0, 1.1, 1.6], "look_at": [0.0, 0.2, 0.0], "fov": 40.0},
        {"name": "concept_side", "pos": [3.0, 0.15, 0.0], "look_at": [0.0, 0.15, 0.0], "ortho": 0.9},
        {"name": "concept_top", "pos": [0.0, 3.0, 0.0001], "look_at": [0.0, 0.0, 0.0], "ortho": 1.4},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
