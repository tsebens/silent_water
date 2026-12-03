"""Crystal jelly (organics): a static glass-clear jelly, a 20 cm dome bell with fine radial ribs, a rim ring set with
small green-blue light points, four frilly oral arms and many fine long tentacles.

Concept #1243: assets/models/organics/crystal_jelly/concept/. Centred on the origin (the whole animal's bounding box),
Y up, front toward +Z (the animal is round, so the front is a convention). Rigged (cadkit skeleton, no script or behaviour): `root`; `rim_0`..`rim_7` (bell sectors, ribs, rim ring, lights);
`arm0_0`..`arm3_2` (a chain per oral arm); `tent0_0`..`tent7_3` (a chain per eighth of the tentacles). All hang from `root`.

Everything is a hand-made shell of triangles (like the sea fan), smooth-shaded: the bell is a thin double-skinned dome,
the ribs, rim ring, arms and tentacles are tubes swept along centrelines. Modelled Z-up (the bell's axis is Z) and
turned into Y-up at the end. Roles are existing ones (no new swatch): the bell `glass` (nearly clear), ribs, rim,
arms and tentacles `anemone_tentacle` (pale sage), the light points `light_crystal` (a faint glowing green).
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

SLUG, GROUP = "crystal_jelly", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000

BELL_R, BELL_H, SKIN = 100.0, 82.0, 3.0      # bell radius (20 cm across), height, wall thickness (mm)
RINGS, SECTORS = 12, 32                       # bell mesh resolution
RIBS, RIB_R = 24, 0.8                         # radial ribs on the dome and their radius
LIGHTS, LIGHT_R = 24, 4.2                     # light points around the rim, and their size
RIM_MINOR = 3.6                               # rim ring tube radius
TENTACLES, TENT_LEN, TENT_R = 44, (210.0, 300.0), 1.3
ARMS, ARM_LEN, ARM_W = 4, 170.0, 13.0
BELL, FINE, LIGHT = "crystal_bell", "crystal_fine", "light_crystal"
SEED = 11
RIM_BONES, ARM_BONES, TENT_GROUPS, TENT_BONES = 8, 3, 8, 4   # rim bones around the bell; bones per oral arm; tentacle groups and bones per group chain
MAX_BIND = 250.0                              # far-binding limit (mm): a tentacle chain bone is about 75 mm long and blends into its neighbour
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
    r = (BELL_R + grow) * math.sin(t) ** 0.92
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


def ribs() -> list[tuple[float, list[tuple]]]:
    """(angle, triangles) per rib."""
    out: list[tuple[float, list[tuple]]] = []
    steps = 10
    for n in range(RIBS):
        a = 2 * math.pi * n / RIBS
        pts = []
        for s in range(steps + 1):
            t = (math.pi / 2) * (0.04 + 0.92 * s / steps)
            r = (BELL_R + 0.8) * math.sin(t) ** 0.92
            z = (BELL_H + 0.8) * (math.cos(t) ** 0.85)
            pts.append(np.array([r * math.cos(a), r * math.sin(a), z]))
        out.append((a, tube(pts, [RIB_R] * (steps + 1), [RIB_R] * (steps + 1), 3)))
    return out


def rim_ring() -> list[tuple]:
    n = 48
    pts = [np.array([(BELL_R + 1.0) * math.cos(2 * math.pi * i / n), (BELL_R + 1.0) * math.sin(2 * math.pi * i / n),
                     0.0]) for i in range(n)]
    pts.append(pts[0].copy())
    # closing the loop duplicates the first point; the end rings coincide and weld in the smooth pass
    return tube(pts, [RIM_MINOR] * len(pts), [RIM_MINOR] * len(pts), 6, up=np.array([0.0, 0.0, 1.0]))


def lights() -> list[tuple]:
    tris: list[tuple] = []
    for i in range(LIGHTS):
        a = 2 * math.pi * (i + 0.5) / LIGHTS
        c = np.array([(BELL_R + 1.0 + RIM_MINOR * 0.7) * math.cos(a), (BELL_R + 1.0 + RIM_MINOR * 0.7) * math.sin(a), 0.5])
        e = [np.array(v) * LIGHT_R for v in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1))]
        top, bot = c + e[4], c + e[5]
        eq = [c + e[0], c + e[2], c + e[1], c + e[3]]
        for q in range(4):
            _orient(tris, (eq[q], eq[(q + 1) % 4], top), c)
            _orient(tris, (eq[q], eq[(q + 1) % 4], bot), c)
    return tris


def tentacles() -> list[tuple[float, list[tuple]]]:
    """(angle, triangles) per tentacle."""
    rng = np.random.default_rng(SEED)
    out: list[tuple[float, list[tuple]]] = []
    steps = 9
    for i in range(TENTACLES):
        a = 2 * math.pi * (i + rng.uniform(-0.3, 0.3)) / TENTACLES
        r0 = rng.uniform(84.0, 92.0)
        length = rng.uniform(*TENT_LEN)
        ph, amp, wl = rng.uniform(0, 6.28), rng.uniform(2.0, 5.0), rng.uniform(1.6, 2.6)
        pts, ws = [], []
        for s in range(steps + 1):
            f = s / steps
            lateral = amp * math.sin(ph + f * wl * math.pi) * f
            r = r0 - 6.0 * f + lateral
            pts.append(np.array([r * math.cos(a), r * math.sin(a), -2.0 - length * f]))
            ws.append(max(TENT_R * (1.0 - 0.7 * f), 0.4))
        out.append((a, tube(pts, ws, ws, 3)))
    return out


def oral_arms() -> list[list[tuple]]:
    rng = np.random.default_rng(SEED + 1)
    out: list[list[tuple]] = []
    steps = 10
    for k in range(ARMS):
        a = 2 * math.pi * k / ARMS + 0.4
        ph = rng.uniform(0, 6.28)
        pts, ws, th = [], [], []
        for s in range(steps + 1):
            f = s / steps
            r = 18.0 + 22.0 * f + 5.0 * math.sin(ph + f * 5.0)
            pts.append(np.array([r * math.cos(a), r * math.sin(a), BELL_H * 0.35 - ARM_LEN * f]))
            ws.append(ARM_W * (1.0 - 0.65 * f) * (1.0 + 0.25 * math.sin(f * 14.0 + ph)))
            th.append(1.3)
        out.append(tube(pts, ws, th, 4, up=np.array([math.cos(a), math.sin(a), 0.0])))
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


def _arm_axis(k: int) -> list[np.ndarray]:
    """Mean centreline of oral arm k (Z-up frame), root to tip."""
    a = 2 * math.pi * k / ARMS + 0.4
    return [np.array([r * math.cos(a), r * math.sin(a), z]) for r, z in
            ((18.0, BELL_H * 0.35), (40.0, BELL_H * 0.35 - ARM_LEN))]


def solids() -> tuple[list[Solid], list[Solid], Skeleton, bd.Shape]:
    """The jelly bound to its skeleton, the same parts unbound, the skeleton, and the bell (centred, Y up)."""
    bell_t = bell()
    rib_l, tent_l, arm_l = ribs(), tentacles(), oral_arms()
    ring_t, light_t = rim_ring(), lights()
    allfaces = faces(bell_t + [t for _, r in rib_l for t in r] + ring_t + light_t + [t for _, r in tent_l for t in r]
                     + [t for r in arm_l for t in r])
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
                          fr((BELL_R * math.cos(a), BELL_R * math.sin(a), 6.0)), "root"))
    for k in range(ARMS):
        bones += lay_chain(f"arm{k}_", [fr(p) for p in _arm_axis(k)], ARM_BONES, "root")
    groups: list[list[list[tuple]]] = [[] for _ in range(TENT_GROUPS)]
    for a, t in tent_l:
        groups[_sector(a, TENT_GROUPS)].append(t)
    for g in range(TENT_GROUPS):
        ga = 2 * math.pi * g / TENT_GROUPS
        top = np.array([88.0 * math.cos(ga), 88.0 * math.sin(ga), -2.0])
        tip = np.array([80.0 * math.cos(ga), 80.0 * math.sin(ga), -2.0 - TENT_LEN[1]])
        bones += lay_chain(f"tent{g}_", [fr(top), fr(tip)], TENT_BONES, "root")
    skel = Skeleton(bones)

    def parts(bound: bool) -> list[Solid]:
        def mk(tris, role, binding):
            return Solid(up(bd.Compound(faces(tris))).moved(shift), role, binding if bound else None, shading="smooth")

        def rim(k):
            return Chain(["root", f"rim_{k}"])
        out = []
        for k in range(RIM_BONES):
            out.append(mk([t for t in bell_t if _tri_sector(t, RIM_BONES) == k], BELL, rim(k)))
        for k in range(RIM_BONES):
            fine = [t for a, r in rib_l if _sector(a, RIM_BONES) == k for t in r] + [t for t in ring_t if _tri_sector(t, RIM_BONES) == k]
            out.append(mk(fine, FINE, rim(k)))
            out.append(mk([t for t in light_t if _tri_sector(t, RIM_BONES) == k], LIGHT, rim(k)))
        for k in range(ARMS):
            out.append(mk(arm_l[k], FINE, Chain([f"arm{k}_{i}" for i in range(ARM_BONES)])))
        for g in range(TENT_GROUPS):
            out.append(mk([t for r in groups[g] for t in r], FINE, Chain([f"tent{g}_{i}" for i in range(TENT_BONES)])))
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
    expect(190.0 <= bhi[0] - blo[0] <= 215.0 and 190.0 <= bhi[2] - blo[2] <= 215.0,
           f"bell {bhi[0] - blo[0]:.0f} x {bhi[2] - blo[2]:.0f} mm across; the concept says about 200")
    expect(60.0 <= bhi[1] - blo[1] <= 100.0, f"bell {bhi[1] - blo[1]:.0f} mm tall; a dome, about 80")
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(hi[0] - lo[0] <= 215.0 and hi[2] - lo[2] <= 215.0,
           f"tentacles stay under the bell's width: {hi[0] - lo[0]:.0f} x {hi[2] - lo[2]:.0f} mm")
    expect(280.0 <= hi[1] - lo[1] <= 420.0, f"bell and tentacles {hi[1] - lo[1]:.0f} mm tall; long fine tentacles")
    expect(abs(hi[1] + lo[1]) < 1.0 and abs(hi[0] + lo[0]) < 1.0, "centred on the origin")
    expect(bhi[1] > hi[1] - 3.0, "the bell is the top of the animal")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "CrystalJelly", skeleton=skel, smooth_tol_mm=SMOOTH_TOL, smooth_ang=SMOOTH_ANG)
    static_pos = np.concatenate([sf[1] for sf in surfaces(static, smooth_tol_mm=SMOOTH_TOL, smooth_ang=SMOOTH_ANG)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND, static_mm=static_pos)
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("CrystalJelly")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Crystal jelly, 20 cm across: a glass-clear dome bell with fine radial ribs, a rim ring set with "
                   "small green-blue light points, four frilly oral arms and many fine long tentacles. "
                   "Smooth-shaded, rigged (root, rim bones, arm and tentacle chains), no script.",
        "tags": ["organic", "jelly", "crystal jelly", "jellyfish", "creature", "glass", "bioluminescent"],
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
        {"name": "concept_primary", "pos": [0.35, 0.3, 0.8], "look_at": c, "fov": 40.0},
        {"name": "concept_side", "pos": [0.0, 0.0, 1.0], "look_at": c, "ortho": 0.5},
        {"name": "underside", "pos": [0.2, -0.6, 0.5], "look_at": [0.0, 0.05, 0.0], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
