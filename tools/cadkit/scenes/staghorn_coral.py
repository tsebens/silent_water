"""Staghorn coral (organics): an 80 cm thicket of cylindrical branches forking like antlers from a short base.

Concept #1225: assets/models/organics/staghorn_coral/concept/. Rigid: no skeleton, script or behaviour. Frame
(organics, asset_process.md section 1): Y up, base on Y=0, centred on X/Z, front toward +Z.

The branches are grown by a seeded recursion: a stout stump, a ring of primary branches splaying outward and upward,
each forking twice or three times, every fork shorter and thinner and bending back toward the vertical. Each branch is
a eight-sided tube of three rings ending in a rounded tip. The whole thicket is scaled to 80 cm across. Branches are tan;
the last band and tip of each twig is cream. Open shells of triangles, smooth-shaded.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "staghorn_coral", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
SPAN_MM = 800.0                 # across, tips included
SIDES = 8                       # sides of every branch tube
SEED = 11
DEPTH = 3                       # forks below the primaries
BODY, TIP = "staghorn_coral_body", "staghorn_coral_tip"


def unit(v: np.ndarray) -> np.ndarray:
    return v / np.linalg.norm(v)


def perp(d: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    a = np.array([0.0, 0.0, 1.0]) if abs(d[2]) < 0.9 else np.array([1.0, 0.0, 0.0])
    u = unit(np.cross(d, a))
    return u, np.cross(d, u)


def rotate(v: np.ndarray, axis: np.ndarray, ang: float) -> np.ndarray:
    axis = unit(axis)
    return v * math.cos(ang) + np.cross(axis, v) * math.sin(ang) + axis * np.dot(axis, v) * (1 - math.cos(ang))


def grow() -> list[dict]:
    """Branches as dicts: p0 (start), pts (ring centres, 3), radii (3), dir (end direction), leaf (bool)."""
    rng = np.random.default_rng(SEED)
    up = np.array([0.0, 1.0, 0.0])
    out: list[dict] = []

    def branch(p0, d, length, r0, depth) -> None:
        pts, radii = [p0], [r0]
        r1 = r0 * 0.78
        cur, p = d, p0
        for k in range(1, 3):
            cur = unit(cur + 0.12 * up + rng.normal(0, 0.05, 3))
            p = p + cur * length / 2.0
            pts.append(p)
            radii.append(r0 + (r1 - r0) * k / 2.0)
        leaf = depth >= DEPTH or length < 55.0
        out.append({"pts": pts, "radii": radii, "dir": cur, "leaf": leaf})
        if leaf:
            return
        n = 3 if (depth < 2 and rng.random() < 0.35) else 2
        phase = rng.uniform(0, 2 * math.pi)
        side = unit(np.cross(cur, perp(cur)[0]))
        for i in range(n):
            ax = rotate(perp(cur)[0], cur, phase + 2 * math.pi * i / n)
            tilt = rng.uniform(0.4, 0.7)
            nd = unit(rotate(cur, ax, tilt))
            branch(p - cur * length * 0.08, nd, length * rng.uniform(0.7, 0.85), radii[-1] * 0.97, depth + 1)

    out.append({"pts": [np.array([0, 0.0, 0]), np.array([0, 25.0, 0]), np.array([0, 55.0, 0])],
                "radii": [42.0, 38.0, 34.0], "dir": up, "leaf": False, "stump": True})
    top = np.array([0.0, 55.0, 0.0])
    for i in range(6):
        ang = 2 * math.pi * i / 6 + rng.uniform(-0.25, 0.25)
        tilt = rng.uniform(0.5, 0.85)
        d = unit(np.array([math.sin(tilt) * math.cos(ang), math.cos(tilt), math.sin(tilt) * math.sin(ang)]))
        branch(top - up * 8.0, d, rng.uniform(150, 190), 30.0, 0)
    return out


def scale_and_centre(bs: list[dict]) -> None:
    allp = np.concatenate([np.array(b["pts"]) for b in bs])
    lo, hi = allp.min(axis=0), allp.max(axis=0)
    # the tips add a little beyond the last ring centre; scale on the centres, then settle with the real bbox
    s = SPAN_MM / max(hi[0] - lo[0], hi[2] - lo[2]) * 0.93
    cx, cz = (lo[0] + hi[0]) / 2, (lo[2] + hi[2]) / 2
    for b in bs:
        b["pts"] = [(p - np.array([cx, 0.0, cz])) * s for p in b["pts"]]
        b["radii"] = [r * s for r in b["radii"]]


def tube(b: dict) -> tuple[list[tuple], list[tuple]]:
    """(body, tip) triangles as point triples, wound outward."""
    pts, radii = b["pts"], b["radii"]
    d0 = unit(pts[1] - pts[0])
    rings = []
    for k, (c, r) in enumerate(zip(pts, radii)):
        d = d0 if k == 0 else unit(pts[k] - pts[k - 1])
        u, v = perp(d)
        rings.append([c + r * (math.cos(2 * math.pi * j / SIDES) * u + math.sin(2 * math.pi * j / SIDES) * v)
                      for j in range(SIDES)])
    body, tip = [], []

    def add(dst, tri, ref, away=True) -> None:
        a, bb, c = tri
        n = np.cross(bb - a, c - a)
        cen = (a + bb + c) / 3.0
        if (np.dot(n, cen - ref) < 0) == away:
            tri = (a, c, bb)
        dst.append(tri)

    for k in range(2):
        dst = tip if (b["leaf"] and k == 1) else body
        ref = (pts[k] + pts[k + 1]) / 2
        for j in range(SIDES):
            j2 = (j + 1) % SIDES
            add(dst, (rings[k][j], rings[k + 1][j], rings[k + 1][j2]), ref)
            add(dst, (rings[k][j], rings[k + 1][j2], rings[k][j2]), ref)
    if b["leaf"]:
        apex = pts[-1] + b["dir"] * radii[-1] * 1.1
        for j in range(SIDES):
            add(tip, (rings[2][j], apex, rings[2][(j + 1) % SIDES]), pts[-1])
    if b.get("stump"):
        base = np.array([pts[0][0], 0.0, pts[0][2]])
        for j in range(SIDES):
            tri = (rings[0][j], rings[0][(j + 1) % SIDES], base)
            n = np.cross(tri[1] - tri[0], tri[2] - tri[0])
            body.append(tri if n[1] < 0 else (tri[0], tri[2], tri[1]))
    return body, tip


def solids() -> list[Solid]:
    bs = grow()
    scale_and_centre(bs)
    body, tip = [], []
    for b in bs:
        t_body, t_tip = tube(b)
        body += t_body
        tip += t_tip

    def faces(tris):
        return [bd.Face(bd.Wire.make_polygon([bd.Vector(*p) for p in t], close=True)) for t in tris]

    return [Solid(bd.Compound(faces(body)), BODY, shading="smooth"),
            Solid(bd.Compound(faces(tip)), TIP, shading="smooth")]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts = solids()
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 0.5, f"base on Y=0, lowest point {lo[1]:.2f} mm")
    expect(abs((hi[0] - lo[0]) - SPAN_MM) < 80.0 and abs((hi[2] - lo[2]) - SPAN_MM) < 80.0,
           f"about 80 cm across: {hi[0] - lo[0]:.0f} x {hi[2] - lo[2]:.0f} mm")
    expect(abs((hi[0] + lo[0]) / 2) < 60.0 and abs((hi[2] + lo[2]) / 2) < 60.0, "centred on X/Z")
    expect(400.0 < hi[1] < 800.0, f"a bush about as tall as it is wide: {hi[1]:.0f} mm")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "StaghornCoral")
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("StaghornCoral")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Staghorn coral: a static, rigid 80 cm thicket of smooth-shaded cylindrical branches forking like "
                   "antlers from a short base, tan with cream tips. Sits on the floor at Y=0, centred on X/Z, front "
                   "toward +Z. No script.",
        "tags": ["staghorn coral", "coral", "reef", "organic", "seabed", "rigid", "branching"],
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
        {"name": "concept_primary", "pos": [0.0, 0.8, 1.3], "look_at": [0.0, 0.3, 0.0], "fov": 40.0},
        {"name": "concept_side", "pos": [2.0, 0.35, 0.0], "look_at": [0.0, 0.35, 0.0], "ortho": 0.6},
        {"name": "concept_top", "pos": [0.0, 2.0, 0.0001], "look_at": [0.0, 0.0, 0.0], "ortho": 0.6},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
