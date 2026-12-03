"""Brain coral (organics): a 60 cm low dome, about 25 cm tall, covered in meandering maze-like ridges and grooves.

Concept #1221: assets/models/organics/brain_coral/concept/. Rigid: no skeleton, script or behaviour. Frame (organics,
asset_process.md section 1): Y up, base on Y=0, centred on X/Z, front toward +Z.

The surface is one polar grid of triangles over an elliptical dome (rings equal in polar angle, 6 i vertices on ring i),
each vertex pushed out along the dome normal by a ridge height read from a domain-warped stripe field (a maze, not a
pattern that repeats). Ridge tops are ochre, the deepest grooves umber; the underside is open (it sits on the floor). The solids are
open shells of triangles, smooth-shaded: the ridges read as rounded relief at this budget.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "brain_coral", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
SPAN_MM = 600.0                 # across, ridges included
HEIGHT_MM = 250.0               # apex, ridges included
RELIEF_MM = 9.0                 # ridge height above the groove floor
RINGS = 36                      # rings from the apex to the base; ring i has 6 i vertices
BASE_R = SPAN_MM / 2 - RELIEF_MM
DOME_H = HEIGHT_MM - RELIEF_MM
PERIOD_MM = 58.0                # ridge to ridge
TOP, GROOVE = "brain_coral_ridge", "brain_coral_groove"
GROOVE_BELOW = -9.0            # a face whose field is under this is groove-coloured


def field(u: np.ndarray, v: np.ndarray) -> np.ndarray:
    """A maze field in [-1, 1] over the plane (mm): two stripe sets at right angles, each bent by the other, summed so
    that stripes meet, end and turn. Ridges are where it is high."""
    k = 2.0 * math.pi / PERIOD_MM
    ru, rv = 0.8 * u + 0.6 * v, -0.6 * u + 0.8 * v
    a = np.sin(k * ru + 1.7 * np.sin(0.4 * k * rv + 1.3) + 0.6 * np.sin(0.4 * k * ru + 0.35 * k * rv))
    b = np.sin(k * rv + 1.7 * np.sin(0.4 * k * ru + 4.1) + 0.6 * np.sin(0.35 * k * ru - 0.4 * k * rv))
    return np.clip(0.55 * (a + b) + 0.25 * np.sin(0.5 * k * (u + 1.7 * v)), -1.0, 1.0)


def relief(f: np.ndarray) -> np.ndarray:
    """Ridge height 0..RELIEF_MM from the field: flat-ish tops and floors, rounded flanks between."""
    t = np.clip((f + 0.5) / 1.0, 0.0, 1.0)
    return RELIEF_MM * t * t * (3.0 - 2.0 * t)


def grid() -> tuple[np.ndarray, list[list[int]]]:
    """Vertex positions (mm) and the ring index lists of the dome. Ring 0 is the apex."""
    pts = [np.array([0.0, DOME_H + 0.0, 0.0])]
    rings = [[0]]
    for i in range(1, RINGS + 1):
        phi = (math.pi / 2) * i / RINGS
        n = 6 * i
        idx = []
        for j in range(n):
            th = 2 * math.pi * j / n
            idx.append(len(pts))
            pts.append(np.array([BASE_R * math.sin(phi) * math.sin(th), DOME_H * math.cos(phi),
                                 BASE_R * math.sin(phi) * math.cos(th)]))
        rings.append(idx)
    return np.array(pts), rings


def displaced(pts: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Push each vertex out along the dome normal by the ridge height; also return the field there."""
    x, y, z = pts[:, 0], pts[:, 1], pts[:, 2]
    n = np.stack([x / BASE_R ** 2, y / DOME_H ** 2, z / BASE_R ** 2], axis=1)
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    # plan the field on arc length (so ridges stay evenly sized down the flanks), not on the squashed plan view
    phi = np.arctan2(np.hypot(x, z), y / DOME_H * BASE_R)
    rho = phi / (math.pi / 2) * BASE_R
    th = np.arctan2(x, z)
    f = field(rho * np.sin(th), rho * np.cos(th))
    # the relief fades in over the crown's first rings so the apex is not a pinch, and holds to the base
    fade = np.clip(phi / 0.12, 0.0, 1.0)
    h = relief(f) * fade + relief(np.array(0.0)) * (1 - fade)
    return pts + n * h[:, None], f


def faces(pos: np.ndarray, rings: list[list[int]], f: np.ndarray) -> tuple[list[bd.Face], list[bd.Face]]:
    """(ridge, groove) triangles, wound outward."""
    tris: list[tuple[int, int, int]] = []
    for r in range(len(rings) - 1):
        a, b = rings[r], rings[r + 1]
        na, nb = len(a), len(b)
        if r == 0:
            tris += [(a[0], b[(j + 1) % nb], b[j]) for j in range(nb)]
            continue
        # walk both rings by angle, advancing whichever next vertex comes first
        i = j = 0
        while i < na or j < nb:
            ta = (i + 1) / na if i < na else 9.0
            tb = (j + 1) / nb if j < nb else 9.0
            if ta <= tb and i < na:
                tris.append((a[i], b[j % nb], a[(i + 1) % na]))
                i += 1
            else:
                tris.append((a[i % na], b[j % nb], b[(j + 1) % nb]))
                j += 1
    top, groove = [], []
    for t in tris:
        p = [pos[k] for k in t]
        c = (p[0] + p[1] + p[2]) / 3.0
        n = np.cross(p[1] - p[0], p[2] - p[0])
        if np.dot(n, c) < 0:
            t = (t[0], t[2], t[1])
        face = bd.Face(bd.Wire.make_polygon([bd.Vector(*pos[k]) for k in t], close=True))
        (groove if np.mean([f[k] for k in t]) < GROOVE_BELOW else top).append(face)
    return top, groove


def solids() -> list[Solid]:
    pts, rings = grid()
    pos, f = displaced(pts)
    top, groove = faces(pos, rings, f)
    out = [Solid(bd.Compound(top), TOP, shading="smooth")]
    if groove:
        out.append(Solid(bd.Compound(groove), GROOVE, shading="smooth"))
    return out


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts = solids()
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 0.5, f"base on Y=0, lowest point {lo[1]:.2f} mm")
    expect(abs((hi[0] - lo[0]) - SPAN_MM) < 12.0 and abs((hi[2] - lo[2]) - SPAN_MM) < 12.0,
           f"about 60 cm across: {hi[0] - lo[0]:.0f} x {hi[2] - lo[2]:.0f} mm")
    expect(abs((hi[0] + lo[0]) / 2) < 3.0 and abs((hi[2] + lo[2]) / 2) < 3.0, "centred on X/Z")
    expect(200.0 < hi[1] < 280.0, f"a low dome about 25 cm tall: {hi[1]:.0f} mm")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "BrainCoral")
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("BrainCoral")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Brain coral: a static, rigid 60 cm dome about 25 cm tall, ochre, covered in smooth-shaded maze-like "
                   "ridges and grooves. Sits on the floor at Y=0, centred on X/Z, front toward +Z. No script.",
        "tags": ["brain coral", "coral", "reef", "organic", "seabed", "rigid"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(hi[1]),
        "mount": "sits on the floor at Y=0, centred on X/Z, front toward +Z",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's two views (three-quarter from above, side)."""
    cams = [
        {"name": "concept_primary", "pos": [0.0, 0.7, 0.6], "look_at": [0.0, 0.08, 0.0], "fov": 40.0},
        {"name": "concept_side", "pos": [1.2, 0.12, 0.0], "look_at": [0.0, 0.12, 0.0], "ortho": 0.4},
        {"name": "concept_top", "pos": [0.0, 1.2, 0.0001], "look_at": [0.0, 0.0, 0.0], "ortho": 0.4},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
