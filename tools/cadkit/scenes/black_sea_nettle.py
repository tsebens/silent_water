"""Black sea nettle (organics): a static dark jelly, an 80 cm domed bell with a scalloped rim, four long thick frilly
oral arms spiralling beneath (about 3 m) and many long thin trailing tentacles; deep maroon-purple, near black.

Concept #1244: assets/models/organics/black_sea_nettle/concept/. Centred on the origin (the whole animal's bounding
box), Y up, front toward +Z (round, so the front is a convention). Rigged (cadkit skeleton, no script or behaviour): `root`;
`rim_0`..`rim_7` (bell sectors); `arm0_0`..`arm3_3` (a chain along each oral arm); `tent0_0`..`tent7_3` (a chain per
eighth of the trailing tentacles). All hang from `root`.

Built like the crystal jelly: hand-made triangle shells, smooth-shaded; the bell a thin double-skinned dome, arms and
tentacles tubes swept along centrelines. Modelled Z-up and turned Y-up at the end. Existing roles only (no new swatch):
bell `organic_cavity` (the darkest), arms and tentacles `creature_shell` (muted rust-red).
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Chain, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count

SLUG, GROUP = "black_sea_nettle", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000

BELL_R, BELL_H, SKIN = 385.0, 300.0, 12.0    # bell radius (80 cm across), height, wall thickness (mm)
RINGS, SECTORS = 12, 48                       # bell mesh resolution
LOBES, LOBE_AMP = 16, 0.035                   # scallops of the rim, depth as a fraction of the radius
TENTACLES, TENT_LEN, TENT_R = 24, (1800.0, 2800.0), 4.5
ARMS, ARM_LEN, ARM_W = 4, 3000.0, 120.0
BELL, ARM = "organic_cavity", "creature_shell"
SEED = 17
RIM_BONES, ARM_BONES, TENT_GROUPS, TENT_BONES = 8, 4, 8, 4   # rim bones round the bell; bones per oral arm; tentacle groups and bones per group chain
MAX_BIND = 800.0                              # far-binding limit (mm): a chain bone is 700-750 mm long and blends into its neighbour; tentacles skin to their group chain
SMOOTH_TOL, SMOOTH_ANG = 1.0, 0.5


def unit(v: np.ndarray) -> np.ndarray:
    return v / np.linalg.norm(v)


def _orient(tris: list[tuple], t, ref) -> None:
    q = np.cross(t[1] - t[0], t[2] - t[0])
    tris.append(t if np.dot(q, (t[0] + t[1] + t[2]) / 3.0 - ref) > 0 else (t[0], t[2], t[1]))


def dome_point(k: int, j: int, grow: float) -> np.ndarray:
    """Bell surface point at ring k (0 crown .. RINGS rim) and sector j; `grow` moves it along the radius (skin)."""
    t = (math.pi / 2) * k / RINGS
    a = 2 * math.pi * j / SECTORS
    r = (BELL_R + grow) * math.sin(t) ** 0.92 * (1.0 + LOBE_AMP * math.sin(t) ** 6 * math.cos(LOBES * a))
    z = (BELL_H + grow) * (math.cos(t) ** 0.85) - 0.0
    return np.array([r * math.cos(a), r * math.sin(a), z])


def _facing(tris: list[tuple], t: tuple, toward: np.ndarray, inward: bool = False) -> None:
    """Add triangle t with its normal pointing away from (or, `inward`, toward) the point `toward`."""
    c = (t[0] + t[1] + t[2]) / 3.0
    _orient(tris, t, 2 * c - toward if inward else toward)


def bell() -> list[tuple]:
    tris: list[tuple] = []
    outer = [[dome_point(k, j, 0.0) for j in range(SECTORS)] for k in range(RINGS + 1)]
    inner = [[dome_point(k, j, -SKIN) for j in range(SECTORS)] for k in range(RINGS + 1)]
    centre = np.array([0.0, 0.0, BELL_H * 0.4])
    for k in range(RINGS):
        for j in range(SECTORS):
            j2 = (j + 1) % SECTORS
            if k == 0:     # the crown ring collapses to the apex: one triangle, not two
                _facing(tris, (outer[0][j], outer[1][j], outer[1][j2]), centre)
                _facing(tris, (inner[0][j], inner[1][j], inner[1][j2]), centre, True)
                continue
            for t in ((outer[k][j], outer[k + 1][j], outer[k + 1][j2]), (outer[k][j], outer[k + 1][j2], outer[k][j2])):
                _facing(tris, t, centre)
            for t in ((inner[k][j], inner[k + 1][j], inner[k + 1][j2]), (inner[k][j], inner[k + 1][j2], inner[k][j2])):
                _facing(tris, t, centre, True)
    o, i = outer[RINGS], inner[RINGS]
    for j in range(SECTORS):      # the lip joining the two skins at the rim, facing down
        j2 = (j + 1) % SECTORS
        for t in ((o[j], o[j2], i[j]), (i[j], o[j2], i[j2])):
            _facing(tris, t, np.array([0.0, 0.0, 1000.0]))
    return tris


def tube(pts: list[np.ndarray], widths: list[float], thick: list[float], sides: int,
         up: np.ndarray | None = None) -> list[tuple]:
    """A tube of `sides` facets along the polyline, elliptical section (width across `u`, thick across `v`)."""
    tris: list[tuple] = []
    rings, centres = [], []
    for i, p in enumerate(pts):
        d = unit(pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)])
        ref = up if up is not None else np.array([1.0, 0.0, 0.0])
        u = np.cross(d, ref)
        if np.linalg.norm(u) < 1e-6:
            u = np.cross(d, np.array([0.0, 1.0, 0.0]))
        u = unit(u)
        v = unit(np.cross(d, u))
        rings.append([p + u * widths[i] * math.cos(2 * math.pi * s / sides + 0.5) +
                      v * thick[i] * math.sin(2 * math.pi * s / sides + 0.5) for s in range(sides)])
        centres.append(p)
    for i in range(len(pts) - 1):
        mid = (centres[i] + centres[i + 1]) / 2
        for s in range(sides):
            s2 = (s + 1) % sides
            _orient(tris, (rings[i][s], rings[i + 1][s], rings[i + 1][s2]), mid)
            _orient(tris, (rings[i][s], rings[i + 1][s2], rings[i][s2]), mid)
    return tris


def tentacles() -> list[tuple[float, list[tuple]]]:
    """(angle, triangles) per tentacle."""
    rng = np.random.default_rng(SEED)
    out: list[tuple[float, list[tuple]]] = []
    steps = 14
    for i in range(TENTACLES):
        a = 2 * math.pi * (i + rng.uniform(-0.3, 0.3)) / TENTACLES
        r0 = rng.uniform(0.8, 0.95) * BELL_R
        length = rng.uniform(*TENT_LEN)
        ph, amp, wl = rng.uniform(0, 6.28), rng.uniform(15.0, 40.0), rng.uniform(1.2, 2.2)
        pts, ws = [], []
        for s_ in range(steps + 1):
            f = s_ / steps
            r = r0 - 0.35 * r0 * f + amp * math.sin(ph + f * wl * math.pi) * f
            pts.append(np.array([r * math.cos(a), r * math.sin(a), -10.0 - length * f]))
            ws.append(max(TENT_R * (1.0 - 0.7 * f), 1.4))
        out.append((a, tube(pts, ws, ws, 3)))
    return out


def oral_arms() -> list[tuple[list[np.ndarray], list[tuple]]]:
    """Four thick frilly ribbons that twist about the bell's axis as they hang: (centreline, triangles) per arm."""
    rng = np.random.default_rng(SEED + 1)
    out: list[tuple[list[np.ndarray], list[tuple]]] = []
    steps = 24
    for k in range(ARMS):
        a0 = 2 * math.pi * k / ARMS + 0.4
        ph = rng.uniform(0, 6.28)
        length = ARM_LEN * rng.uniform(0.9, 1.0)
        pts, ws, th = [], [], []
        for s_ in range(steps + 1):
            f = s_ / steps
            a = a0 + 2.2 * math.pi * f
            r = 60.0 + 70.0 * math.sin(math.pi * f) + 25.0 * f
            pts.append(np.array([r * math.cos(a), r * math.sin(a), BELL_H * 0.35 - length * f]))
            ws.append(ARM_W * (1.0 - 0.6 * f) * (1.0 + 0.3 * math.sin(f * 30.0 + ph)))
            th.append(14.0 * (1.0 - 0.4 * f))
        out.append((pts, tube(pts, ws, th, 4, up=np.array([1.0, 0.3, 0.0]))))
    return out


def faces(tris: list[tuple]) -> list[bd.Face]:
    return [bd.Face(bd.Wire.make_polygon([bd.Vector(*p) for p in t], close=True)) for t in tris]


def up(shape: bd.Shape) -> bd.Shape:
    """Z-up modelling frame to Y-up."""
    return shape.rotate(axis=bd.Axis.X, angle=-90)


def _sector(angle_rad: float, n: int) -> int:
    """Which of n equal sectors, centred on angles 2*pi*i/n, an angle in the XY plane (Z-up frame) falls in."""
    return int(((math.degrees(angle_rad) + 180.0 / n + 360.0) % 360.0) // (360.0 / n))


def _tri_sector(t: tuple, n: int) -> int:
    c = (t[0] + t[1] + t[2]) / 3.0
    return _sector(math.atan2(c[1], c[0]), n)


def solids() -> tuple[list[Solid], list[Solid], Skeleton, bd.Shape]:
    """The nettle bound to its skeleton, the same parts unbound, the skeleton, and the bell (centred, Y up)."""
    bell_t = bell()
    arm_l, tent_l = oral_arms(), tentacles()
    allfaces = faces(bell_t + [t for _, r in arm_l for t in r] + [t for _, r in tent_l for t in r])
    lo, hi = bbox_mm(up(bd.Compound(allfaces)))
    shift = bd.Location((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -(lo[2] + hi[2]) / 2))
    sx, sy, sz = shift.position.X, shift.position.Y, shift.position.Z

    def fr(p) -> tuple[float, float, float]:
        """A point in the Z-up modelling frame, in the final centred Y-up frame."""
        return (float(p[0]) + sx, float(p[2]) + sy, float(-p[1]) + sz)

    bones = [Bone("root", fr((0.0, 0.0, BELL_H * 0.9)), fr((0.0, 0.0, BELL_H * 0.5)))]
    for k in range(RIM_BONES):
        a = 2 * math.pi * k / RIM_BONES
        bones.append(Bone(f"rim_{k}", fr((0.45 * BELL_R * math.cos(a), 0.45 * BELL_R * math.sin(a), BELL_H * 0.55)),
                          fr((BELL_R * math.cos(a), BELL_R * math.sin(a), 20.0)), "root"))
    for k, (pts, _) in enumerate(arm_l):
        bones += lay_chain(f"arm{k}_", [fr(p) for p in pts], ARM_BONES, "root")
    groups: list[list[list[tuple]]] = [[] for _ in range(TENT_GROUPS)]
    for a, t in tent_l:
        groups[_sector(a, TENT_GROUPS)].append(t)
    for g in range(TENT_GROUPS):
        ga = 2 * math.pi * g / TENT_GROUPS
        top = np.array([0.87 * BELL_R * math.cos(ga), 0.87 * BELL_R * math.sin(ga), -10.0])
        tip = np.array([0.57 * BELL_R * math.cos(ga), 0.57 * BELL_R * math.sin(ga), -10.0 - TENT_LEN[1]])
        bones += lay_chain(f"tent{g}_", [fr(top), fr(tip)], TENT_BONES, "root")
    skel = Skeleton(bones)

    def parts(bound: bool) -> list[Solid]:
        def mk(tris, role, binding):
            return Solid(up(bd.Compound(faces(tris))).moved(shift), role, binding if bound else None, shading="smooth")

        out = []
        for k in range(RIM_BONES):
            out.append(mk([t for t in bell_t if _tri_sector(t, RIM_BONES) == k], BELL, Chain(["root", f"rim_{k}"])))
        for k, (_, tr) in enumerate(arm_l):
            out.append(mk(tr, ARM, Chain([f"arm{k}_{i}" for i in range(ARM_BONES)])))
        for g in range(TENT_GROUPS):
            out.append(mk([t for r in groups[g] for t in r], ARM, Chain([f"tent{g}_{i}" for i in range(TENT_BONES)])))
        return out
    bell_shape = up(bd.Compound(faces(bell_t))).moved(shift)
    return parts(True), parts(False), skel, bell_shape


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts, static, skel, bell_shape = solids()
    expect_bone_count(skel, SLUG)
    want = 1 + RIM_BONES + ARMS * ARM_BONES + TENT_GROUPS * TENT_BONES
    expect(len(skel.bones) == want, f"{len(skel.bones)} bones is not the {want} planned")
    blo, bhi = bbox_mm(bell_shape)
    expect(750.0 <= bhi[0] - blo[0] <= 850.0 and 750.0 <= bhi[2] - blo[2] <= 850.0,
           f"bell {bhi[0] - blo[0]:.0f} x {bhi[2] - blo[2]:.0f} mm across; the arc says about 800")
    expect(220.0 <= bhi[1] - blo[1] <= 340.0, f"bell {bhi[1] - blo[1]:.0f} mm tall; a dome")
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    arms = bbox_mm(bd.Compound([p.shape for p in parts if p.role == ARM]))
    expect(2700.0 <= arms[1][1] - arms[0][1] <= 3300.0, f"oral arms {arms[1][1] - arms[0][1]:.0f} mm long; about 3 m")
    expect(hi[0] - lo[0] <= 1200.0 and hi[2] - lo[2] <= 1200.0,
           f"animal stays slender: {hi[0] - lo[0]:.0f} x {hi[2] - lo[2]:.0f} mm")
    expect(abs(hi[1] + lo[1]) < 1.0 and abs(hi[0] + lo[0]) < 1.0, "centred on the origin")
    expect(bhi[1] > hi[1] - 3.0, "the bell is the top of the animal")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "BlackSeaNettle", skeleton=skel, smooth_tol_mm=SMOOTH_TOL, smooth_ang=SMOOTH_ANG)
    static_pos = np.concatenate([sf[1] for sf in surfaces(static, smooth_tol_mm=SMOOTH_TOL, smooth_ang=SMOOTH_ANG)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND, static_mm=static_pos)
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("BlackSeaNettle")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Black sea nettle, 80 cm across: a near-black maroon domed bell with a scalloped rim, four long thick "
                   "frilly oral arms spiralling to about 3 m and long thin trailing tentacles. Smooth-shaded, rigged (root, rim bones, arm and tentacle chains), no script.",
        "tags": ["organic", "jelly", "black sea nettle", "jellyfish", "creature", "dark"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(hi[1] - lo[1]),
        "mount": "centred on the origin, Y up, front toward +Z; rigged, no behaviour",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    c = [0.0, 0.0, 0.0]
    cams = [
        {"name": "concept_primary", "pos": [3.0, 1.2, 6.5], "look_at": c, "fov": 40.0},
        {"name": "concept_side", "pos": [0.0, 0.0, 8.0], "look_at": c, "ortho": 4.2},
        {"name": "underside", "pos": [2.0, -4.5, 4.5], "look_at": [0.0, 0.2, 0.0], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
