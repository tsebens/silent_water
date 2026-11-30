"""Whip coral (organics): about eight thin unbranched stalks of different heights, most coiled into a loose spiral at
the tip, covered in tiny polyps, on a small base pad.

Concept #1246: assets/models/organics/whip_coral/concept/. Rig (arc #1496): a `root` bone in the pad and a chain of
STALK_BONES bones `s<k>_0`.. up each stalk k (one stalk per chain, polyps skinned with their own stalk), 41 bones;
the pad follows `root`. The mesh at rest is the static coral's. No script or behaviour here; the shared SeaweedSway
drives the bones by name. Frame (organics,
asset_process.md section 1): Y up, base on Y=0, centred on X/Z, front toward +Z.

Each stalk is a six-sided tube along a centreline: a wavy rise leaning outward, then (for the coiled ones) a planar
spiral of falling radius in a vertical plane. Rings are carried by parallel transport. The polyps are a radial bump on
selected rings, smooth-shaded, not extra geometry. Stalks in organic_ochre (the existing pale orange-tan role), the pad in organic_umber. No new swatch.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count

SLUG, GROUP = "whip_coral", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
HEIGHT_MM = 1500.0              # tallest point
SIDES = 6
BODY, BASE = "organic_ochre", "organic_umber"

# azimuth (deg) of the lean, rooted at (r, az); height of the straight rise; coil radius (0 = no coil); coil dir (deg)
STALKS = [
    # base_r, base_az, rise_h, lean, coil_r, coil_az, thick
    (30.0, 100.0, 1270.0, 120.0, 105.0, 20.0, 15.0),     # tallest, coiled to the right
    (50.0, 200.0, 960.0, 190.0, 95.0, 190.0, 13.0),      # coiled out to the left
    (60.0, 330.0, 880.0, 170.0, 90.0, 330.0, 13.0),      # coiled out to the right
    (45.0, 20.0, 1050.0, 60.0, 0.0, 0.0, 12.0),           # plain, curving
    (40.0, 250.0, 760.0, 90.0, 70.0, 80.0, 12.0),        # short, coiled toward the back
    (55.0, 150.0, 640.0, 110.0, 0.0, 0.0, 11.0),         # short, plain
    (25.0, 290.0, 1110.0, 60.0, 80.0, 280.0, 13.0),       # coiled
    (50.0, 60.0, 520.0, 80.0, 0.0, 0.0, 11.0),           # shortest, plain
]
STRAIGHT_RINGS = 26
COIL_RINGS = 30
STALK_BONES = 5                # bones in each stalk's chain
MAX_BIND = 0.5                 # far-binding limit, fraction of HEIGHT_MM (the coils loop back past their own stalk)


def centreline(s: tuple) -> np.ndarray:
    r, az, rise, lean, coil_r, coil_az, _ = s
    a = math.radians(az)
    base = np.array([r * math.cos(a), 6.0, r * math.sin(a) * 0.8])
    la = math.radians(az)
    lean_dir = np.array([math.cos(la), 0.0, math.sin(la)])
    pts = []
    for i in range(STRAIGHT_RINGS):
        t = i / (STRAIGHT_RINGS - 1)
        sway = 22.0 * math.sin(2 * math.pi * 1.3 * t + az) * t
        pts.append(base + np.array([0.0, rise * t, 0.0]) + lean_dir * lean * t * t
                   + np.array([-lean_dir[2], 0.0, lean_dir[0]]) * sway)
    top = pts[-1]
    if coil_r <= 0.0:
        # a plain whip ends in a small hook
        u = np.array([math.cos(math.radians(az + 40)), 0.0, math.sin(math.radians(az + 40))])
        hook = 70.0
        for i in range(1, 9):
            f = i / 8.0
            ph = f * math.pi * 0.55
            pts.append(top + u * hook * (1 - math.cos(ph)) + np.array([0.0, hook * math.sin(ph), 0.0]))
        return np.array(pts)
    u = np.array([math.cos(math.radians(coil_az)), 0.0, math.sin(math.radians(coil_az))])
    c = top + u * coil_r
    phimax = 3.2 * math.pi
    for i in range(1, COIL_RINGS):
        phi = phimax * i / (COIL_RINGS - 1)
        rr = coil_r * (1.0 - 0.72 * phi / phimax)
        pts.append(c + rr * (-math.cos(phi) * u + math.sin(phi) * np.array([0.0, 1.0, 0.0])))
    return np.array(pts)


def tube(pts: np.ndarray, r0: float, r1: float, seed: int) -> list[tuple]:
    n = len(pts)
    tans = np.gradient(pts, axis=0)
    tans /= np.linalg.norm(tans, axis=1)[:, None]
    ref = np.array([1.0, 0.0, 0.0])
    a = np.cross(tans[0], ref)
    a /= np.linalg.norm(a)
    rings = []
    rng = np.random.default_rng(seed)
    for i in range(n):
        if i:
            a = a - np.dot(a, tans[i]) * tans[i]
            a /= np.linalg.norm(a)
        b = np.cross(tans[i], a)
        t = i / (n - 1)
        r = r0 + (r1 - r0) * t
        ring = []
        for j in range(SIDES):
            th = 2 * math.pi * j / SIDES
            polyp = 1.0 + (0.55 if (i + j) % 2 == 0 and rng.random() < 0.8 else 0.0)
            ring.append(pts[i] + r * polyp * (math.cos(th) * a + math.sin(th) * b))
        rings.append(ring)
    tris = []
    for i in range(n - 1):
        for j in range(SIDES):
            j2 = (j + 1) % SIDES
            p, q, s_, t_ = rings[i][j], rings[i + 1][j], rings[i + 1][j2], rings[i][j2]
            tris.append((p, q, s_))
            tris.append((p, s_, t_))
    tip = pts[-1] + tans[-1] * r1 * 0.8
    for j in range(SIDES):
        tris.append((rings[-1][j], tip, rings[-1][(j + 1) % SIDES]))
    return tris


def pad() -> list[tuple]:
    """A small low lumpy pad, open underneath."""
    n, rows = 20, 4
    rng = np.random.default_rng(3)
    ph = rng.uniform(0, 2 * math.pi, 2)
    grid = []
    for i in range(rows + 1):
        t = i / rows
        row = []
        for j in range(n):
            th = 2 * math.pi * j / n
            rr = 170.0 * (1.0 + 0.18 * math.sin(3 * th + ph[0]) + 0.08 * math.sin(5 * th + ph[1])) * t
            y = 38.0 * math.sqrt(max(0.0, 1.0 - t ** 3))
            row.append(np.array([rr * math.cos(th), y, rr * math.sin(th) * 0.8]))
        grid.append(row)
    tris = []
    for i in range(rows):
        for j in range(n):
            j2 = (j + 1) % n
            a, b, c, d = grid[i][j], grid[i + 1][j], grid[i + 1][j2], grid[i][j2]
            tris.append((a, b, c))
            if i:
                tris.append((a, c, d))
    return tris


def orient(tris: list[tuple], centre_of) -> list[tuple]:
    """Wind every triangle so its normal points away from `centre_of(centroid)`."""
    out = []
    for a, b, c in tris:
        n = np.cross(b - a, c - a)
        out.append((a, b, c) if np.dot(n, (a + b + c) / 3.0 - centre_of((a + b + c) / 3.0)) > 0 else (a, c, b))
    return out


def faces(tris: list[tuple]) -> list[bd.Face]:
    return [bd.Face(bd.Wire.make_polygon([bd.Vector(*map(float, p)) for p in t], close=True)) for t in tris]


def bone_names(k: int) -> list[str]:
    return [f"s{k}_{i}" for i in range(STALK_BONES)]


def solids() -> tuple[list[Solid], list[Solid], Skeleton]:
    """The coral bound to its skeleton, and the same parts unbound."""
    bones = [Bone("root", (0.0, 4.0, 0.0), (0.0, 40.0, 0.0))]
    bound, static = [], []
    for k, s in enumerate(STALKS):
        pts = centreline(s)
        bones += lay_chain(f"s{k}_", pts, STALK_BONES, "root")
        t = tube(pts, s[6], s[6] * 0.5, 40 + k)
        # outward from the nearest centreline point
        tris = orient(t, lambda c, p=pts: p[int(np.argmin(np.linalg.norm(p - c, axis=1)))])
        bound.append(Solid(bd.Compound(faces(tris)), BODY, Chain(bone_names(k)), shading="smooth"))
        static.append(Solid(bd.Compound(faces(tris)), BODY, shading="smooth"))
    padt = orient(pad(), lambda c: np.array([0.0, -300.0, 0.0]))
    bound.append(Solid(bd.Compound(faces(padt)), BASE, Rigid("root"), shading="smooth"))
    static.append(Solid(bd.Compound(faces(padt)), BASE, shading="smooth"))
    return bound, static, Skeleton(bones)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts, static, skel = solids()
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 0.5, f"base on Y=0, lowest point {lo[1]:.2f} mm")
    expect(hi[1] <= HEIGHT_MM + 1.0 and hi[1] > 0.9 * HEIGHT_MM, f"about 1.5 m tall, at most: {hi[1]:.0f} mm")
    expect(abs((hi[0] + lo[0]) / 2) < 120.0 and abs((hi[2] + lo[2]) / 2) < 120.0, "centred on X/Z")
    expect_bone_count(skel, SLUG)
    expect(len(skel.bones) == 1 + STALK_BONES * len(STALKS), f"{len(skel.bones)} bones is not a root plus a chain per stalk")
    expect(all(skel.bone(f"s{k}_0").parent == "root" for k in range(len(STALKS))), "every stalk chain hangs from the root")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "WhipCoral", skeleton=skel)
    static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND * HEIGHT_MM, static_mm=static_pos)
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("WhipCoral")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Whip coral: a rigged clump of eight thin unbranched pale-orange stalks of different "
                   "heights, most coiled into a loose spiral at the tip, covered in tiny polyps, on a small pad. "
                   "Up to 1.5 m tall, smooth-shaded. Sits on the floor at Y=0, centred on X/Z, front toward +Z. "
                   "Rigged: a root bone and a 5-bone chain per stalk (s<k>_0..s<k>_4). No script.",
        "tags": ["whip coral", "coral", "reef", "organic", "seabed", "rigged", "spiral"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(hi[1]),
        "mount": "sits on the floor at Y=0, centred on X/Z, front toward +Z",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's two views (three-quarter, side)."""
    cams = [
        {"name": "concept_primary", "pos": [0.0, 1.0, 2.6], "look_at": [0.0, 0.7, 0.0], "fov": 40.0},
        {"name": "concept_side", "pos": [3.0, 0.75, 0.0], "look_at": [0.0, 0.75, 0.0], "ortho": 1.7},
        {"name": "concept_top", "pos": [0.0, 3.0, 0.0001], "look_at": [0.0, 0.0, 0.0], "ortho": 0.7},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
