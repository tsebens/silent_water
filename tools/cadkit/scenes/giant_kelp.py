"""giant_kelp: a rigged giant kelp plant (organics, M26). Concept #1219, scene arc #1281, rig arc #1282, docs/asset_process.md section 11.

Brief: a root-like holdfast with its base on Y=0, 7 straight rope-like stipes rising close together, wrinkled blades on
small bladders along them, and a drooping canopy of long blades at the top. Smooth-shaded; olive and golden-brown.
Three heights, named by the plant's height: `giant_kelp_h8` 8 m, `giant_kelp` 14 m (the default) and `giant_kelp_h20` 20 m.
Blade length and width, stipe radius and holdfast size grow with the height, so a tall plant is a scaled-up short one;
blade counts do not, which keeps every variant inside the 8,000 triangle budget.

Frame: the holdfast centred on X/Z at the origin, base on Y=0; the plant stands straight up. Modelled Z-up (mm) and
turned into Y-up at the end. Roles, all `giant_kelp_*` on the fibrous family (fibres run up, +Y), on the existing swatches: holdfast (stipe_brown),
stipe (kelp_olive), blade_olive (kelp_olive), blade_gold and bladder (kelp_gold). No new swatch.

Rig: a `root` bone in the holdfast and, per stipe k, a chain `s<k>_0`..`s<k>_4` laid up the stipe and hung from the root
(36 bones). Each stipe is skinned along its chain; the holdfast and its roots follow `root`; every lower blade and bladder
is bound rigidly to the bone of its own stipe nearest its attachment, and each canopy to the top bone of the stipe it
hangs from, so a stipe's blades and canopy are shared by its chain. The mesh at rest is the static plant's.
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

SLUG, GROUP = "giant_kelp", "organics"
USES: list[str] = []

HEIGHTS = {"h8": 8000.0, "default": 14000.0, "h20": 20000.0}
DEFAULT = "default"
BUDGET = 8000
TOL = 0.01                                    # the stated height, +/- 1 %
STIPES = 7
STIPE_BONES = 5                               # bones per stipe, base to top
MAX_BIND = 0.45                               # far-binding limit, fraction of H: a canopy blade (0.3 H long, arching and drooping) hangs from the top bone
STIPE_STEPS = 12
STIPE_SIDES = 6
CREASE = 70.0                                 # smooth across hexagon and bladder facets, keep blade edges hard
BLADE_STEPS, CANOPY_STEPS = 6, 9
ROOTS = 8
# stipe k: (azimuth deg, base radius fraction of H, lean deg at top, lean azimuth deg)
STIPE_SPEC = [(0, 0.0, 2, 0), (50, 0.006, 3, 20), (110, 0.006, 2, 140), (170, 0.006, 4, 200),
              (230, 0.006, 3, 250), (290, 0.006, 2, 300), (340, 0.005, 3, 350)]
# lower blades: (stipe, fraction of stipe height, azimuth deg, length fraction of H, twist deg, bladder)
LOWER = [(0, .30, 20, .062, 60, 1), (1, .36, 80, .066, 100, 1), (2, .33, 150, .058, 40, 0), (3, .30, 215, .064, 130, 1),
         (4, .38, 280, .060, 80, 0), (5, .34, 330, .066, 20, 1), (6, .32, 120, .056, 110, 0),
         (2, .46, 10, .068, 70, 1), (4, .48, 100, .070, 30, 1), (0, .50, 190, .064, 120, 0), (6, .52, 250, .066, 50, 1),
         (1, .55, 310, .062, 90, 0), (3, .57, 50, .068, 140, 1), (5, .60, 170, .070, 60, 1),
         (0, .63, 260, .066, 100, 0), (4, .66, 20, .064, 40, 1), (2, .68, 130, .068, 80, 1), (6, .70, 300, .062, 120, 0),
         (1, .73, 200, .066, 30, 1), (3, .75, 70, .060, 90, 0), (5, .77, 240, .062, 110, 1), (0, .80, 340, .058, 50, 0),
         (2, .83, 160, .056, 70, 1), (4, .85, 280, .054, 100, 0)]
CANOPY_N = 36
CANOPY_LEN = 0.30                             # fraction of H
BLADDER_R = 0.0050                            # fraction of H


def vec(*a: float) -> np.ndarray:
    return np.array(a, dtype=float)


def centreline(base: np.ndarray, az: float, tilts: list[float], length: float, steps: int):
    """Points of a bent line in the vertical plane at azimuth az, tilt (from vertical, toward the azimuth) interpolated
    through `tilts`; returns the points and each segment's tangent."""
    u = vec(math.cos(math.radians(az)), math.sin(math.radians(az)), 0.0)
    pts, tans = [base.copy()], []
    for i in range(steps):
        f = (i + 0.5) / steps * (len(tilts) - 1)
        k = min(int(f), len(tilts) - 2)
        th = math.radians(tilts[k] + (tilts[k + 1] - tilts[k]) * (f - k))
        t = math.sin(th) * u + math.cos(th) * vec(0, 0, 1)
        tans.append(t)
        pts.append(pts[-1] + t * length / steps)
    return pts, tans


def wire(points: list[np.ndarray]) -> bd.Wire:
    return bd.Wire.make_polygon([bd.Vector(*map(float, p)) for p in points], close=True)


def tube(pts, tans, r0: float, r1: float, sides: int = STIPE_SIDES) -> bd.Shape:
    """A tapered polygonal rope along the points: a ruled loft of rings square to the line."""
    wires = []
    for i, p in enumerate(pts):
        t = tans[0] if i == 0 else tans[-1] if i == len(tans) else (tans[i - 1] + tans[i]) / 2
        t = t / np.linalg.norm(t)
        ref = vec(0, 1, 0) if abs(t[1]) < 0.9 else vec(1, 0, 0)
        a = np.cross(t, ref)
        a /= np.linalg.norm(a)
        b = np.cross(t, a)
        r = r0 + (r1 - r0) * i / (len(pts) - 1)
        ang = 360.0 / sides
        wires.append(wire([p + r * (math.cos(math.radians(ang * k)) * a + math.sin(math.radians(ang * k)) * b) for k in range(sides)]))
    return bd.Solid.make_loft(wires, ruled=True)


def blade(pts, tans, az: float, twist: float, width: float, thick: float, ruffle: float = 0.25) -> bd.Shape:
    """A wrinkled strap: a ruled loft of thin rectangles along the line, narrow at both ends, edges swinging alternately."""
    n = len(pts)
    v = vec(-math.sin(math.radians(az)), math.cos(math.radians(az)), 0.0)
    wires = []
    for i, p in enumerate(pts):
        s = i / (n - 1)
        t = tans[min(i, len(tans) - 1)]
        b = np.cross(t, v)
        b /= np.linalg.norm(b)
        w = v * math.cos(math.radians(twist * s)) + b * math.sin(math.radians(twist * s))
        w /= np.linalg.norm(w)
        nrm = np.cross(t, w)
        nrm /= np.linalg.norm(nrm)
        wd = max(width * 0.3, width * math.sin(math.pi * (0.1 + 0.9 * s ** 0.8)) ** 0.5)
        sign = 1.0 if i % 2 == 0 else -1.0
        left, right = wd / 2 * (1 + sign * ruffle), wd / 2 * (1 - sign * ruffle)
        h = thick / 2
        wires.append(wire([p - left * w - h * nrm, p + right * w - h * nrm, p + right * w + h * nrm, p - left * w + h * nrm]))
    return bd.Solid.make_loft(wires, ruled=True)


def bladder(centre: np.ndarray, r: float) -> bd.Shape:
    wires = []
    for lat in (-70, -35, 0, 35, 70):
        rr, z = r * math.cos(math.radians(lat)), r * math.sin(math.radians(lat))
        wires.append(wire([centre + vec(rr * math.cos(math.radians(45 * (k + .5))), rr * math.sin(math.radians(45 * (k + .5))), 1.25 * z) for k in range(8)]))
    return bd.Solid.make_loft(wires, ruled=True)


def up(shape: bd.Shape) -> bd.Shape:
    return shape.rotate(axis=bd.Axis.X, angle=-90)


def stipe_line(k: int, H: float, stipe_h: float):
    az, rf, lean, lean_az = STIPE_SPEC[k]
    base = vec(rf * H * math.cos(math.radians(az)), rf * H * math.sin(math.radians(az)), 0.02 * H * 0.3)
    return centreline(base, lean_az, [0.0, lean * 0.6, lean], stipe_h, STIPE_STEPS)


def plant(H: float, vs: float = 1.0):
    """The parts at height parameter H, as (shape, role, bind) in the Z-up frame, before the final shift to Y=0, and the
    stipe centrelines. `bind` is ("root",), ("chain", k), ("near", k, point) or ("top", k)."""
    hold_h = 0.004 * H
    # the stipes are 0.9 of the height, the canopy arches the last 0.10
    top_target = H
    stipe_h = 0.76 * H * vs
    parts: list[tuple[bd.Shape, str]] = []
    parts.append((prism(8, 0.016 * H, hold_h * 2.2, chamfer_top=0.003 * H, rotation_deg=22.5), "giant_kelp_holdfast", ("root",)))
    # root-like holdfast: ROOTS tapered ropes leaving the mound outward and down
    for i in range(ROOTS):
        az = 360.0 / ROOTS * i + 12.0 * (i % 2)
        rl = (0.030 + 0.012 * (i % 3)) * H
        base = vec(0.006 * H * math.cos(math.radians(az)), 0.006 * H * math.sin(math.radians(az)), 0.005 * H)
        pts, tans = centreline(base, az, [75.0, 105.0, 140.0], rl, 6)
        parts.append((tube(pts, tans, 0.0030 * H, 0.0008 * H, sides=5), "giant_kelp_holdfast", ("root",)))
    stipes = [stipe_line(k, H, stipe_h) for k in range(STIPES)]
    r0, r1 = 0.0050 * H, 0.0030 * H
    for k, (pts, tans) in enumerate(stipes):
        parts.append((tube(pts, tans, r0, r1), "giant_kelp_stipe", ("chain", k)))
    # blades and bladders along the stipes
    for j, (k, f, az, lf, tw, bl) in enumerate(LOWER):
        pts, tans = stipes[k]
        fi = f * STIPE_STEPS
        i = min(int(fi), STIPE_STEPS - 1)
        p = pts[i] + (pts[i + 1] - pts[i]) * (fi - i)
        length = lf * H * 1.8
        bp, bt = centreline(p, az, [25.0, 50.0, 72.0], length, BLADE_STEPS)
        w = length / 4.2
        parts.append((blade(bp, bt, az, tw, w, max(w * 0.07, 0.0012 * H)), "giant_kelp_blade_gold" if j % 3 else "giant_kelp_blade_olive", ("near", k, p)))
        if bl:
            bc = p + vec(math.cos(math.radians(az)), math.sin(math.radians(az)), 0) * BLADDER_R * H * 1.4 + vec(0, 0, BLADDER_R * H * 0.8)
            parts.append((bladder(bc, BLADDER_R * H), "giant_kelp_bladder", ("near", k, bc)))
    # the canopy: long blades from the stipe tops, arching out and drooping
    for j in range(CANOPY_N):
        k = j % STIPES
        pts, tans = stipes[k]
        az = (j * 137.5) % 360.0
        length = CANOPY_LEN * H * (0.8 + 0.3 * ((j * 7) % 5) / 4.0)
        t0 = 5.0 + 15.0 * ((j * 3) % 4) / 3.0
        cp, ct = centreline(pts[-1], az, [t0, 30.0 + 10.0 * (j % 3), 85.0, 150.0 + 12.0 * ((j * 5) % 3)], length, CANOPY_STEPS)
        w = length / 3.4
        parts.append((blade(cp, ct, az, 40.0 + 50.0 * (j % 3), w, max(w * 0.06, 0.0012 * H), ruffle=0.3),
                      "giant_kelp_blade_olive" if j % 2 else "giant_kelp_blade_gold", ("top", k)))
    return parts, stipes


def extent(parts) -> tuple[float, float]:
    boxes = [bbox_mm(up(s)) for s, *_ in parts]
    return min(b[0][1] for b in boxes), max(b[1][1] for b in boxes)


def yup(p: np.ndarray, lift: float) -> tuple[float, float, float]:
    """A Z-up modelling point in the final frame of the solids (`up`, then the shift of `lift` mm up)."""
    return (float(p[0]), float(p[2]) + lift, float(-p[1]))


def bone_names(k: int) -> list[str]:
    return [f"s{k}_{i}" for i in range(STIPE_BONES)]


def nearest_bone(skel: Skeleton, names: list[str], p: tuple[float, float, float]) -> str:
    """The bone among `names` whose head-to-tail segment is nearest the point (mm)."""
    def dist(n: str) -> float:
        b = skel.bone(n)
        a, t, q = np.array(b.head), np.array(b.tail), np.array(p)
        u = float(np.clip((q - a) @ (t - a) / max((t - a) @ (t - a), 1e-12), 0.0, 1.0))
        return float(np.linalg.norm(q - (a + u * (t - a))))
    return min(names, key=dist)


def solids(name: str) -> tuple[list[Solid], list[Solid], Skeleton]:
    """The plant at its height, bound to its skeleton, and the same parts unbound. The stipe length is fitted (three
    passes) so the highest point lands on the stated height."""
    H = HEIGHTS[name]
    vs = 1.0
    for _ in range(3):  # a fixed number of passes: an early exit could flip on platform float noise and change the mesh
        lo, top = extent(plant(H, vs)[0])
        vs = round(vs * (1.0 + (H - (top - lo)) / (0.9 * H)), 4)
    parts, stipes = plant(H, vs)
    lo, _top = extent(parts)
    lift = -lo
    hold_h = 0.004 * H
    bones = [Bone("root", (0.0, 0.2 * hold_h, 0.0), (0.0, 1.6 * hold_h, 0.0))]
    for k, (pts, _tans) in enumerate(stipes):
        bones += lay_chain(f"s{k}_", [yup(p, lift) for p in pts], STIPE_BONES, "root")
    skel = Skeleton(bones)
    bound, static = [], []
    for shape, role, b in parts:
        if b[0] == "root":
            bind = Rigid("root")
        elif b[0] == "chain":
            bind = Chain(bone_names(b[1]))
        elif b[0] == "top":
            bind = Rigid(f"s{b[1]}_{STIPE_BONES - 1}")
        else:
            bind = Rigid(nearest_bone(skel, bone_names(b[1]), yup(b[2], lift)))
        sh = up(shape).moved(bd.Location((0, lift, 0)))
        bound.append(Solid(sh, role, bind, shading="smooth", crease_deg=CREASE))
        static.append(Solid(sh, role, shading="smooth", crease_deg=CREASE))
    return bound, static, skel


def checks(name: str, sol: list[Solid], tris: int) -> None:
    H = HEIGHTS[name]
    lo = [min(bbox_mm(s.shape)[0][i] for s in sol) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in sol) for i in range(3)]
    expect(abs(lo[1]) < 0.01, f"{name}: base on Y=0, not {lo[1]:.2f} mm")
    expect(abs(hi[1] - H) <= TOL * H, f"{name}: {hi[1]:.0f} mm tall; the brief says {H:.0f} mm +/- 1 %")
    expect(abs(lo[0] + hi[0]) < 0.2 * (hi[0] - lo[0]) and abs(lo[2] + hi[2]) < 0.2 * (hi[2] - lo[2]),
           f"{name}: holdfast roughly centred on X/Z: x {lo[0]:.0f}..{hi[0]:.0f}, z {lo[2]:.0f}..{hi[2]:.0f}")
    expect(lo[0] < 0.0 < hi[0] and lo[2] < 0.0 < hi[2], f"{name}: bounds enclose the origin")
    expect(STIPES in range(6, 9), f"{name}: {STIPES} stipes; the brief says 6 to 8")
    expect(tris <= BUDGET, f"{name}: {tris} triangles; the budget is {BUDGET}")
    for s in sol:
        expect(s.shape.is_valid and s.shape.volume > 0.0, f"{name}: every part is a valid solid")


def scene_name(name: str) -> str:
    return SLUG if name == DEFAULT else f"{SLUG}_{name}"


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    tris_max = 0
    for name in HEIGHTS:
        sol, static, skel = solids(name)
        sn = scene_name(name)
        expect_bone_count(skel, f"{SLUG} {name}")
        expect(len(skel.bones) == 1 + STIPES * STIPE_BONES, f"{name}: {len(skel.bones)} bones is not a root plus {STIPE_BONES} per stipe")
        expect(all(skel.bone(f"s{k}_0").parent == "root" and all(skel.bone(f"s{k}_{i}").parent == f"s{k}_{i - 1}"
                                                               for i in range(1, STIPE_BONES)) for k in range(STIPES)),
               f"{name}: each stipe's chain hangs from the root")
        rep = export_solids_glb(sol, d / f"{sn}.glb", "GiantKelp", skeleton=skel)
        static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
        check_skinned_glb(d / f"{sn}.glb", f"{SLUG} {name}", max_bind_mm=MAX_BIND * HEIGHTS[name], static_mm=static_pos)
        checks(name, sol, rep["triangles"])
        tris_max = max(tris_max, rep["triangles"])
        s = Scene("GiantKelp")
        s.node("Body", instance=rep["glb"])
        s.write(d / f"{sn}.tscn")
        if name == DEFAULT:
            names = skel.names()
            hi = [max(bbox_mm(x.shape)[1][i] for x in sol) for i in range(3)]
            lo = [min(bbox_mm(x.shape)[0][i] for x in sol) for i in range(3)]
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Giant kelp, 14 m tall by default (variants 8 m and 20 m): a root-like holdfast on the floor, 7 straight "
                   "rope-like olive stipes, wrinkled golden-brown blades on small bladders along them and a drooping canopy "
                   "at the top. Rigged: a root bone and a 5-bone chain per stipe. Smooth-shaded; no script.",
        "tags": ["organic", "kelp", "giant_kelp", "flora", "rigged", "stipes", "canopy"],
        "scene": res(d / f"{SLUG}.tscn"),
        "variants": {n: res(d / f"{scene_name(n)}.tscn") for n in HEIGHTS},
        "footprint_mm": [round(hi[0] - lo[0], 1), round(hi[2] - lo[2], 1)],
        "stand_out_mm": round(hi[1], 1),
        "mount": "holdfast on Y=0, centred on X/Z at the origin; stands straight up; variants by height; rigged, no behaviour",
        "triangles": tris_max,
    }, bones=names)
    return {"slug": SLUG, "triangles": tris_max}


def _cameras(d) -> None:
    H = HEIGHTS[DEFAULT] / 1000.0
    c = [0.0, H / 2, 0.0]
    cams = [
        {"name": "concept_front", "pos": [0.0, H / 2, 30.0], "look_at": c, "ortho": H * 1.1},
        {"name": "three_quarter", "pos": [14.0, H * 0.55, 22.0], "look_at": c, "fov": 40.0},
        {"name": "canopy", "pos": [5.0, H * 0.92, 9.0], "look_at": [0.0, H * 0.88, 0.0], "fov": 45.0},
        {"name": "base", "pos": [2.0, 1.2, 3.5], "look_at": [0.0, 0.6, 0.0], "fov": 45.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
