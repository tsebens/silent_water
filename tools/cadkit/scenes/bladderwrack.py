"""bladderwrack: a rigged bladderwrack (organics, M26). Concept #1229, scene arc #1443, rig arc #1444, docs/asset_process.md section 11.

Brief: about 50 cm tall, a small holdfast with its base on Y=0, a short stipe, flat leathery fronds that fork repeatedly,
each with a midrib, and pairs of round air bladders flanking the midribs. Smooth-shaded, olive green-brown.

Frame: centred on X/Z at the origin, front toward +Z; the fan spreads in the XY plane (thin in Z). Modelled Z-up (mm) and
turned into Y-up at the end. Roles, all `bladderwrack_*` on the fibrous family (fibres up), existing swatches: holdfast (stipe_brown; holdfast, stipe),
frond (kelp_olive; fronds, midribs), bladder (kelp_gold). No new swatch. No script or behaviour.

Rig: a `root` bone in the holdfast and, per primary frond k (five), a chain `s<k>_0`..`s<k>_3` laid up the frond and hung from
the root (21 bones). A primary strap and its midrib are skinned along its chain; the holdfast, stipe and root bladders follow
`root`; every forked frond and every bladder is bound rigidly to the bone of its own primary's chain nearest its attachment,
so thin parts share the chains. The mesh at rest is the static plant's.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb, prism, surfaces
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "bladderwrack", "organics"
USES: list[str] = []

H = 500.0                      # total height, mm
TOL = 0.02
BUDGET = 8000
CREASE = 70.0
STEPS = 5
FRONDS = 5                    # primary fronds, one chain each
FROND_BONES = 4               # bones per chain, base to tip
MAX_BIND = 0.6                # far-binding limit, fraction of H: a twice-forked frond hangs from the tip bone of its primary


def vec(*a: float) -> np.ndarray:
    return np.array(a, dtype=float)


def wire(points: list[np.ndarray]) -> bd.Wire:
    return bd.Wire.make_polygon([bd.Vector(*map(float, p)) for p in points], close=True)


def path(start: np.ndarray, tilt0: float, tilt1: float, length: float, y_drift: float):
    """A line in the fan plane (X right, Z up, tilt from vertical toward +X), tilt eased from tilt0 to tilt1, with a slow
    drift in Y. Returns points and tilts (degrees) at each point."""
    pts, tilts = [start.copy()], [tilt0]
    for i in range(STEPS):
        f = (i + 0.5) / STEPS
        th = tilt0 + (tilt1 - tilt0) * f
        t = vec(math.sin(math.radians(th)), y_drift / length, math.cos(math.radians(th)))
        pts.append(pts[-1] + t * length / STEPS)
        tilts.append(tilt0 + (tilt1 - tilt0) * (i + 1) / STEPS)
    return pts, tilts


def axes(th: float):
    t = vec(math.sin(math.radians(th)), 0, math.cos(math.radians(th)))
    w = vec(math.cos(math.radians(th)), 0, -math.sin(math.radians(th)))
    return t, w, vec(0, 1, 0)


def strap(pts, tilts, w0: float, w1: float, thick: float, bulge: float = 0.0) -> bd.Shape:
    wires = []
    n = len(pts)
    for i, p in enumerate(pts):
        s = i / (n - 1)
        wd = w0 + (w1 - w0) * s + bulge * math.sin(math.pi * s)
        _, w, nrm = axes(tilts[i])
        h = thick / 2 * (1.0 if i < n - 1 else 0.7)
        wires.append(wire([p - wd / 2 * w - h * nrm, p + wd / 2 * w - h * nrm, p + wd / 2 * w + h * nrm, p - wd / 2 * w + h * nrm]))
    return bd.Solid.make_loft(wires, ruled=True)


def tube(pts, tilts, r0: float, r1: float, sides: int = 5) -> bd.Shape:
    wires = []
    n = len(pts)
    for i, p in enumerate(pts):
        r = r0 + (r1 - r0) * i / (n - 1)
        _, w, nrm = axes(tilts[i])
        wires.append(wire([p + r * (math.cos(math.radians(360 / sides * k)) * w + math.sin(math.radians(360 / sides * k)) * nrm) for k in range(sides)]))
    return bd.Solid.make_loft(wires, ruled=True)


def bladder(centre: np.ndarray, r: float) -> bd.Shape:
    wires = []
    for lat in (-75, -38, 0, 38, 75):
        rr, z = r * math.cos(math.radians(lat)), r * math.sin(math.radians(lat))
        wires.append(wire([centre + vec(rr * math.cos(math.radians(45 * (k + .5))), rr * math.sin(math.radians(45 * (k + .5))), z) for k in range(8)]))
    return bd.Solid.make_loft(wires, ruled=True)


def up(shape: bd.Shape) -> bd.Shape:
    return shape.rotate(axis=bd.Axis.X, angle=-90)


def frond(parts, start, tilt, length, width, level: int, y: float, k: float, pairs: tuple[float, ...], c: int, line: list) -> None:
    """One strap with a midrib; forks at its tip into two, narrower and shorter. `c` is the primary's index; a primary's own
    centreline goes into `line`. Binds: ("chain", c), ("near", c, point) or ("root",)."""
    L = length * k
    end_tilt = tilt * 0.55
    pts, tilts = path(start, tilt, end_tilt, L, y)
    w0, w1 = width * 0.4, width * 0.6
    if level == 0:
        line.extend(pts)
        bind = ("chain", c)
    else:
        bind = ("near", c, pts[0])
    parts.append((strap(pts, tilts, w0, w1, 5.0, bulge=width * 0.38), "bladderwrack_frond", bind))
    parts.append((strap(pts, tilts, 6.0, 5.0, 8.0), "bladderwrack_frond", bind))
    for fr in pairs:
        i = max(1, min(STEPS - 1, round(fr * STEPS)))
        _, w, _ = axes(tilts[i])
        f = i / STEPS
        wd = w0 + (w1 - w0) * f + width * 0.38 * math.sin(math.pi * f)
        for sgn in (-1.0, 1.0):
            bc = pts[i] + sgn * wd * 0.27 * w
            parts.append((bladder(bc, 10.5 - 1.5 * level), "bladderwrack_bladder", ("near", c, bc)))
    if level < 2:
        spread = 26.0 - 4.0 * level
        for j, sgn in enumerate((-1.0, 1.0)):
            if level == 1 and j == 0 and abs(tilt) < 20:
                continue
            frond(parts, pts[-1], end_tilt + sgn * spread, length * 0.62, width * 0.72, level + 1, y * 0.5 - sgn * 6.0, k,
                  (0.55,) if level == 0 else (), c, line)


def plant(k: float):
    parts: list[tuple[bd.Shape, str, tuple]] = []
    parts.append((prism(8, 62.0, 18.0, chamfer_top=8.0, rotation_deg=22.5), "bladderwrack_holdfast", ("root",)))
    for i in range(6):
        a = 360.0 / 6 * i
        parts.append((bladder(vec(48 * math.cos(math.radians(a)), 48 * math.sin(math.radians(a)), 16.0), 10.0), "bladderwrack_holdfast", ("root",)))
    spts, stilts = path(vec(0, 0, 10.0), 0.0, 0.0, 24.0, 0.0)
    parts.append((tube(spts, stilts, 11.0, 7.0), "bladderwrack_holdfast", ("root",)))
    top = spts[-1]
    prim = [(-50.0, 190.0, 46.0, -9.0), (-26.0, 215.0, 50.0, 7.0), (-3.0, 230.0, 52.0, -4.0),
            (21.0, 220.0, 50.0, 9.0), (47.0, 190.0, 46.0, -7.0)]
    lines: list[list[np.ndarray]] = [[] for _ in prim]
    for c, (tilt, length, width, y) in enumerate(prim):
        frond(parts, top + vec(0, y * 0.2, 0), tilt, length, width, 0, y, k, (0.35, 0.65, 0.9), c, lines[c])
    return parts, lines


def yup(p: np.ndarray, lift: float) -> tuple[float, float, float]:
    """A Z-up modelling point in the final frame of the solids (`up`, then the shift of `lift` mm up)."""
    return (float(p[0]), float(p[2]) + lift, float(-p[1]))


def bone_names(c: int) -> list[str]:
    return [f"s{c}_{i}" for i in range(FROND_BONES)]


def nearest_bone(skel: Skeleton, names: list[str], p: tuple[float, float, float]) -> str:
    """The bone among `names` whose head-to-tail segment is nearest the point (mm)."""
    def dist(n: str) -> float:
        b = skel.bone(n)
        a, t, q = np.array(b.head), np.array(b.tail), np.array(p)
        u = float(np.clip((q - a) @ (t - a) / max((t - a) @ (t - a), 1e-12), 0.0, 1.0))
        return float(np.linalg.norm(q - (a + u * (t - a))))
    return min(names, key=dist)


def solids() -> tuple[list[Solid], list[Solid], Skeleton]:
    """The plant bound to its skeleton, and the same parts unbound."""
    k = 1.0
    for _ in range(3):  # a fixed number of fitting passes so the mesh cannot flip on float noise
        parts, _lines = plant(k)
        top = max(bbox_mm(up(s))[1][1] for s, *_ in parts)
        k = round(k * (H / top) ** 1.0, 4)
    parts, lines = plant(k)
    lift = -min(bbox_mm(up(s))[0][1] for s, *_ in parts)
    bones = [Bone("root", (0.0, 4.0, 0.0), (0.0, 30.0, 0.0))]
    for c, line in enumerate(lines):
        bones += lay_chain(f"s{c}_", [yup(p, lift) for p in line], FROND_BONES, "root")
    skel = Skeleton(bones)
    bound, static = [], []
    for shape, role, b in parts:
        if b[0] == "root":
            bind = Rigid("root")
        elif b[0] == "chain":
            bind = Chain(bone_names(b[1]))
        else:
            bind = Rigid(nearest_bone(skel, bone_names(b[1]), yup(b[2], lift)))
        sh = up(shape).moved(bd.Location((0, lift, 0)))
        bound.append(Solid(sh, role, bind, shading="smooth", crease_deg=CREASE))
        static.append(Solid(sh, role, shading="smooth", crease_deg=CREASE))
    return bound, static, skel


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sol, static, skel = solids()
    expect_bone_count(skel, SLUG)
    expect(len(skel.bones) == 1 + FRONDS * FROND_BONES, f"{len(skel.bones)} bones is not a root plus {FROND_BONES} per primary frond")
    expect(all(skel.bone(f"s{c}_0").parent == "root" and all(skel.bone(f"s{c}_{i}").parent == f"s{c}_{i - 1}"
                                                           for i in range(1, FROND_BONES)) for c in range(FRONDS)),
           "each frond's chain hangs from the root")
    lo = [min(bbox_mm(s.shape)[0][i] for s in sol) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in sol) for i in range(3)]
    expect(abs(lo[1]) < 0.01, f"base on Y=0, not {lo[1]:.2f} mm")
    expect(abs(hi[1] - H) <= TOL * H, f"{hi[1]:.0f} mm tall; the brief says {H:.0f} mm +/- 2 %")
    expect(lo[0] < 0.0 < hi[0] and lo[2] < 0.0 < hi[2], f"bounds enclose the origin: x {lo[0]:.0f}..{hi[0]:.0f}, z {lo[2]:.0f}..{hi[2]:.0f}")
    for s in sol:
        expect(s.shape.is_valid and s.shape.volume > 0.0, "every part is a valid solid")
    rep = export_solids_glb(sol, d / f"{SLUG}.glb", "Bladderwrack", skeleton=skel)
    static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND * H, static_mm=static_pos)
    tris = rep["triangles"]
    expect(tris <= BUDGET, f"{tris} triangles; the budget is {BUDGET}")
    s = Scene("Bladderwrack")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Bladderwrack, 50 cm tall: a small holdfast, a short stipe and flat olive fronds that fork repeatedly, each "
                   "with a midrib and pairs of round air bladders, fanned out facing +Z. Rigged: a root bone and a 4-bone chain per primary frond. Smooth-shaded; no script.",
        "tags": ["organic", "seaweed", "bladderwrack", "flora", "rigged", "fronds", "bladders"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0], 1), round(hi[2] - lo[2], 1)],
        "stand_out_mm": round(hi[1], 1),
        "mount": "holdfast on Y=0, centred on X/Z at the origin; the fan faces +Z; rigged, no behaviour",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    c = [0.0, 0.26, 0.0]
    cams = [
        {"name": "concept_primary", "pos": [0.5, 0.45, 1.4], "look_at": c, "fov": 40.0},
        {"name": "concept_front", "pos": [0.0, 0.26, 3.0], "look_at": c, "ortho": 0.62},
        {"name": "concept_side", "pos": [3.0, 0.26, 0.0], "look_at": c, "ortho": 0.62},
        {"name": "fronds", "pos": [0.15, 0.4, 0.5], "look_at": [0.0, 0.33, 0.0], "fov": 45.0},
        {"name": "base", "pos": [0.2, 0.12, 0.3], "look_at": [0.0, 0.05, 0.0], "fov": 45.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
