"""Tube worms (organics): a ~1.2 m cluster of tall white banded tubes of different heights, each topped with a bright red
feathery plume. Concept #1253: assets/models/organics/tube_worms/concept/. Rigged (M27.34): no script or behaviour.
Frame (organics, asset_process.md section 1): Y up, base on Y=0, centred on X/Z, front toward +Z.

Each tube is an open smooth-shaded shell leaning gently outward from the middle of the cluster, cut into bands along its
length that alternate between two pale roles; a dark-free hollow rim dips into the mouth. Each plume is a fan of flat
pointed blades splaying out of the mouth, longer on the tall tubes. Shorter tubes round the edge, tallest in the middle.
Roles: tubes `fish_white`, bands and mouth `creature_bone`, plumes `squid_fin` (all existing; no new swatch; the plume is
a coral red, the reddest world role there is).

Rig: a `root` bone at the foot of the cluster and, per tube k (fourteen), a chain `s<k>_0`..`s<k>_2` laid up the tube's
centreline and on past its mouth into the plume, hung from the root (43 bones). Each tube's bands and rim are skinned
along its own chain; its plume is bound rigidly to the tip bone. The mesh at rest is the static cluster's.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "tube_worms", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
HEIGHT_MM = 1200.0
TUBE, BAND, PLUME = "tube_worm_tube", "tube_worm_band", "tube_worm_plume"
SIDES, SEGS = 10, 11             # tube section and rings along its length
BLADES = 7                       # plume blades per tube
LEAF_U, LEAF_V = 4, 4
TUBE_BONES = 3                   # bones per tube chain, base first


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


def faces(tris: list[tuple]) -> list[bd.Face]:
    return [bd.Face(bd.Wire.make_polygon([bd.Vector(*p) for p in t], close=True)) for t in tris]


def frame(d: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    ref = np.array([0.0, 0.0, 1.0]) if abs(d[2]) < 0.9 else np.array([1.0, 0.0, 0.0])
    u = unit(np.cross(d, ref))
    return u, np.cross(d, u)


def ring_at(c: np.ndarray, u: np.ndarray, v: np.ndarray, r: float) -> list[np.ndarray]:
    return [c + u * r * math.cos(2 * math.pi * j / SIDES) + v * r * math.sin(2 * math.pi * j / SIDES) for j in range(SIDES)]


def blade(base: np.ndarray, d: np.ndarray, wide: np.ndarray, length: float, half_w: float, thick: float,
          out: list) -> None:
    """A flat pointed feather blade from `base` along `d`, broad along `wide`, curling gently outward at the tip."""
    thin = unit(np.cross(wide, d))
    rings, centres = [], []
    for i in range(LEAF_U + 1):
        t = i / LEAF_U
        c = base + d * length * t
        prof = math.sin(math.pi * (0.1 + 0.85 * t) ** 0.8) if t < 1.0 else 0.0
        w, th = half_w * (0.3 + 0.7 * prof), thick * (0.5 + 0.5 * prof)
        rings.append([c + wide * w * math.cos(2 * math.pi * j / LEAF_V) + thin * th * math.sin(2 * math.pi * j / LEAF_V)
                      for j in range(LEAF_V)])
        centres.append(c)
    strip(rings, centres, out)
    cap(rings[-1], centres[-1], centres[-1] + (centres[-1] - centres[-2]) * 0.5, out)
    cap(rings[0], centres[0], base - d * 2.0, out)


# (x, z, height mm, radius mm): tallest toward the middle, shorter and thinner round the edge
TUBES = [
    (0, 0, 930, 40), (-95, -30, 860, 38), (80, -60, 800, 37), (30, 100, 740, 38), (-70, 85, 690, 36),
    (150, 30, 610, 34), (-165, 10, 600, 34), (0, -150, 640, 34), (110, 135, 500, 33), (-120, -125, 480, 33),
    (200, -100, 420, 30), (-45, 175, 380, 30), (-215, 105, 330, 28), (65, -205, 340, 29),
]


def bone_names(k: int) -> list[str]:
    return [f"s{k}_{i}" for i in range(TUBE_BONES)]


def tube(x: float, z: float, h: float, r: float, k: int, rig: bool) -> tuple[list[Solid], list[Bone]]:
    base = np.array([x, 0.0, z])
    out_xz = np.array([x, 0.0, z])
    n = np.linalg.norm(out_xz)
    outward = out_xz / n if n > 1e-6 else np.array([0.0, 0.0, 0.0])
    lean = min(0.42, n / 520.0)                       # lean outward more the further from the middle
    d = unit(outward * math.sin(lean) + np.array([0.0, math.cos(lean), 0.0]))
    length = h / d[1]
    u, v = frame(d)
    rings, centres = [], []
    for i in range(SEGS + 1):
        t = i / SEGS
        c = base + d * length * t + outward * 12.0 * math.sin(math.pi * t)     # a slight bow
        rr = r * (1.0 + 0.5 * (1 - t) ** 4 - 0.07 * t)                         # flares into the cluster at the foot
        rings.append(ring_at(c, u, v, rr))
        centres.append(c)
    lift = np.array([0.0, -min(p[1] for r_ in rings for p in r_), 0.0])       # the tilted foot must not dip below Y=0
    rings = [[p + lift for p in r_] for r_ in rings]
    centres = [c + lift for c in centres]
    top = centres[-1]
    # bands: split rings into runs; irregular runs of tube and band colour
    runs, i = [], 0
    pat = [3, 1, 2, 1, 3, 1, 1, 2, 1, 1]
    flip = 0
    while i < SEGS:
        step = pat[(i + k) % len(pat)] if flip == 0 else 1
        step = min(step, SEGS - i)
        runs.append((i, i + step, flip))
        i += step
        flip = 1 - flip
    plen = 120.0 + 0.2 * h
    names = bone_names(k)
    tube_bind = Chain(names) if rig else None
    plume_bind = Rigid(names[-1]) if rig else None
    line = [c.copy() for c in centres] + [top + d * plen * 0.9]
    bones = lay_chain(f"s{k}_", line, TUBE_BONES, "root")
    parts: list[Solid] = []
    for a, b, f in runs:
        tris: list = []
        strip(rings[a:b + 1], centres[a:b + 1], tris)
        parts.append(Solid(bd.Compound(faces(tris)), BAND if f else TUBE, tube_bind, shading="smooth"))
    # rim and hollow mouth: the wall turns inward and dips, closed at the bottom of the hollow
    rim: list = []
    inner_r = r * 0.62
    ring_in = ring_at(top - d * 4.0, u, v, inner_r)
    ring_deep = ring_at(top - d * 55.0, u, v, inner_r * 0.9)
    rim_rings = [rings[-1], ring_in, ring_deep]
    rim_centres = [top, top - d * 4.0, top - d * 55.0]
    for q in range(2):
        for j in range(SIDES):
            j2 = (j + 1) % SIDES
            for t in ((rim_rings[q][j], rim_rings[q + 1][j], rim_rings[q + 1][j2]),
                      (rim_rings[q][j], rim_rings[q + 1][j2], rim_rings[q][j2])):
                # the rim faces up and inward: wind away from the axis below the mouth
                rim.append(oriented(t, top - d * 30.0 if q == 1 else top + d * 80.0))
    cap(ring_deep, rim_centres[2], top - d * 62.0, rim)
    # the inner wall faces the axis: flip those (wound away from a point on the axis, so reverse)
    inner = [(t[0], t[2], t[1]) if all(np.linalg.norm(np.cross(p - top, d)) < inner_r + 1 for p in t) and (t[0] @ d) < top @ d
             else t for t in rim]
    parts.append(Solid(bd.Compound(faces(inner)), BAND, tube_bind, shading="smooth"))
    # plume: a fan of blades out of the mouth, taller tubes carry longer plumes
    plume: list = []
    for b in range(BLADES):
        ang = 2 * math.pi * b / BLADES + k * 0.7
        splay = 0.28 + 0.12 * (b % 3)
        radial = u * math.cos(ang) + v * math.sin(ang)
        bd_ = unit(d * math.cos(splay) + radial * math.sin(splay))
        wide = unit(np.cross(bd_, np.cross(radial, bd_))) if True else radial
        wide = unit(np.cross(bd_, d)) if abs(np.dot(bd_, d)) < 0.999 else u
        blade(top - d * 20.0, bd_, wide, plen * (0.8 + 0.2 * ((b * 5 + k) % 4) / 3.0), 26.0, 5.0, plume)
    parts.append(Solid(bd.Compound(faces(plume)), PLUME, plume_bind, shading="smooth"))
    return parts, bones


def solids(rig: bool = True) -> tuple[list[Solid], Skeleton]:
    parts: list[Solid] = []
    bones = [Bone("root", (0.0, 0.0, 0.0), (0.0, 30.0, 0.0))]
    for k, (x, z, h, r) in enumerate(TUBES):
        p, b = tube(float(x), float(z), float(h), float(r), k, rig)
        parts += p
        bones += b
    return parts, Skeleton(bones)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts, skel = solids()
    static, _ = solids(rig=False)
    expect_bone_count(skel, SLUG)
    expect(len(skel.bones) == 1 + len(TUBES) * TUBE_BONES, f"{len(skel.bones)} bones is not a root plus {TUBE_BONES} per tube")
    expect(all(skel.bone(f"s{k}_0").parent == "root" and all(skel.bone(f"s{k}_{i}").parent == f"s{k}_{i - 1}"
                                                           for i in range(1, TUBE_BONES)) for k in range(len(TUBES))),
           "each tube's chain hangs from the root")
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 1.0, f"base on Y=0, lowest point {lo[1]:.2f} mm")
    expect(1100.0 < hi[1] < 1300.0, f"cluster about 1.2 m tall: {hi[1]:.0f} mm")
    w, dp = hi[0] - lo[0], hi[2] - lo[2]
    expect(450.0 < w < 1100.0 and 450.0 < dp < 1100.0, f"a cluster, not a single tube: {w:.0f} x {dp:.0f} mm")
    expect(abs((hi[0] + lo[0]) / 2) < 60.0 and abs((hi[2] + lo[2]) / 2) < 60.0, "centred on X and Z")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "TubeWorms", skeleton=skel)
    static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=450.0, static_mm=static_pos)
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("TubeWorms")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Tube worms: a rigged 1.2 m cluster of tall white banded tubes of different heights, each topped "
                   "with a bright red feathery plume, smooth-shaded. A root bone and a 3-bone chain per tube (plume on the tip bone). Base on Y=0, centred on X/Z, front toward +Z. No script.",
        "tags": ["tube worms", "tubeworm", "vent", "organic", "seabed", "rigged", "cold seep"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(w), round(dp)],
        "stand_out_mm": round(hi[1]),
        "mount": "sits on the floor at Y=0, centred on X/Z; rigged, no behaviour",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's front and side views, and a three-quarter."""
    cams = [
        {"name": "concept_primary", "pos": [0.0, 0.6, 2.8], "look_at": [0.0, 0.55, 0.0], "fov": 40.0},
        {"name": "concept_side", "pos": [2.8, 0.6, 0.0], "look_at": [0.0, 0.55, 0.0], "fov": 40.0},
        {"name": "three_quarter", "pos": [1.9, 0.9, 2.0], "look_at": [0.0, 0.55, 0.0], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
