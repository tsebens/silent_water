"""Atolla jelly (organics): a static deep-sea jelly, a 15 cm domed bell on a thicker darker crown band, a blue ring on
top, about twenty stiff tapered tentacles and one much longer trailing tentacle. Deep crimson.

Concept #1256: assets/models/organics/atolla_jelly/concept/. Centred on the origin (the whole animal's bounding box),
Y up, front toward +Z (round, so the front is a convention). Rigged (cadkit skeleton, no script or behaviour): `root`
(the crown); `rim_0`..`rim_5` (bell sectors, rim and band); `tent0_0`..`tent3_2` (a chain per quarter of the twenty
short tentacles); `long_0`..`long_5` (a chain down the long trailing tentacle). All hang from `root`.

Built like the black sea nettle: hand-made triangle shells (surfaces of revolution and swept tubes), smooth-shaded
where organic; the groove where the dome meets the crown band is a real crease, kept crisp by the crease angle.
Modelled Z-up and turned Y-up at the end. Existing roles only (no new swatch): bell `squid_fin` (coral red),
crown band and tentacles `creature_shell` (darker rust-red), the ring on top `fish_blue`.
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

SLUG, GROUP = "atolla_jelly", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000

BELL_R, BELL_Z0, BELL_H, SKIN = 66.0, 16.0, 54.0, 3.0   # dome radius, rim height, rise above the rim, wall (mm)
BAND_R0, BAND_R1, BAND_Z0, BAND_Z1 = 56.0, 79.0, -10.0, 16.0   # crown band: inner and outer radius, bottom and top (mm)
RING_R, RING_MINOR, RING_SINK = 30.0, 1.6, 0.4          # the blue ring on the dome's top
RINGS, SECTORS = 10, 32
TENTACLES, TENT_LEN, TENT_R0, TENT_R1 = 20, 100.0, 4.6, 1.3
TENT_RADIUS, TENT_SPLAY = 62.0, 0.3                    # where they leave the band (mm), outward travel as a fraction of length
LONG_LEN, LONG_R0, LONG_R1 = 330.0, 5.0, 1.6
SEED = 5
RIM_BONES, TENT_GROUPS, TENT_BONES, LONG_BONES = 6, 4, 3, 6   # bell sectors; tentacle groups and bones per group chain; long-tentacle chain
MAX_BIND = 150.0     # far-binding limit (mm): a short tentacle skins to its quarter's chain, up to ~90 mm off it
BELL, BAND, RING = "squid_fin", "creature_shell", "fish_blue"
SMOOTH_TOL, SMOOTH_ANG = 1.0, 0.5


def unit(v: np.ndarray) -> np.ndarray:
    return v / np.linalg.norm(v)


def _add(tris: list[tuple], t: tuple, outward: np.ndarray) -> None:
    n = np.cross(t[1] - t[0], t[2] - t[0])
    ln = np.linalg.norm(n)
    if ln < 1e-3:
        return      # a sliver where a profile touches the axis
    tris.append(t if np.dot(n, outward) > 0 else (t[0], t[2], t[1]))


def revolve(profile: list[tuple[float, float]], sectors: int = SECTORS) -> list[tuple]:
    """A closed surface of revolution about Z. `profile` is a closed loop of (r, z) traced clockwise (r right, z up),
    so the outside is on the left of travel; the last point joins the first."""
    tris: list[tuple] = []
    n = len(profile)
    for i in range(n):
        (r0, z0), (r1, z1) = profile[i], profile[(i + 1) % n]
        for j in range(sectors):
            a0, a1 = 2 * math.pi * j / sectors, 2 * math.pi * (j + 1) / sectors
            am = (a0 + a1) / 2
            out = np.array([-(z1 - z0) * math.cos(am), -(z1 - z0) * math.sin(am), r1 - r0])
            p00 = np.array([r0 * math.cos(a0), r0 * math.sin(a0), z0])
            p01 = np.array([r0 * math.cos(a1), r0 * math.sin(a1), z0])
            p10 = np.array([r1 * math.cos(a0), r1 * math.sin(a0), z1])
            p11 = np.array([r1 * math.cos(a1), r1 * math.sin(a1), z1])
            _add(tris, (p00, p10, p11), out)
            _add(tris, (p00, p11, p01), out)
    return tris


def dome_profile() -> list[tuple[float, float]]:
    """Apex, down the outside to the rim, back up the underside to the centre."""
    def pt(k: int, grow: float, lift: float) -> tuple[float, float]:
        t = (math.pi / 2) * k / RINGS
        r = (BELL_R + grow) * math.sin(t) ** 0.9
        return r, BELL_Z0 + lift + (BELL_H - lift * 0.5) * math.cos(t) ** 0.85
    outer = [pt(k, 0.0, 0.0) for k in range(RINGS + 1)]
    inner = [pt(k, -SKIN, -SKIN) for k in range(RINGS, -1, -1)]
    return outer + inner


def band_profile() -> list[tuple[float, float]]:
    """A rounded bar (stadium) section, clockwise: thicker than the bell wall and a little proud of it."""
    rc, zc = (BAND_R0 + BAND_R1) / 2, (BAND_Z0 + BAND_Z1) / 2
    hr, hz = (BAND_R1 - BAND_R0) / 2, (BAND_Z1 - BAND_Z0) / 2
    pts = []
    for k in range(16):      # superellipse, clockwise from the top
        a = math.pi / 2 - 2 * math.pi * k / 16
        c, s = math.cos(a), math.sin(a)
        pts.append((rc + hr * math.copysign(abs(c) ** 0.6, c), zc + hz * math.copysign(abs(s) ** 0.6, s)))
    return pts


def ring() -> list[tuple]:
    """A thin torus lying in the dome's crown, sunk into it so only the upper side shows."""
    t = math.asin((RING_R / BELL_R) ** (1 / 0.9))
    zc = BELL_Z0 + BELL_H * math.cos(t) ** 0.85 - RING_SINK
    prof = [(RING_R + RING_MINOR * math.cos(a), zc + RING_MINOR * math.sin(a)) for a in
            [math.pi / 2 - 2 * math.pi * k / 8 for k in range(8)]]
    return revolve(prof, 48)


def tube(pts: list[np.ndarray], radii: list[float], sides: int) -> list[tuple]:
    """A round tube of `sides` facets along the polyline, capped at the tip."""
    tris: list[tuple] = []
    rings, ctr = [], []
    for i, p in enumerate(pts):
        d = unit(pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)])
        u = np.cross(d, np.array([0.0, 0.0, 1.0]))
        if np.linalg.norm(u) < 1e-6:
            u = np.array([1.0, 0.0, 0.0])
        u = unit(u)
        v = unit(np.cross(d, u))
        rings.append([p + radii[i] * (u * math.cos(2 * math.pi * s / sides + 0.4) + v * math.sin(2 * math.pi * s / sides + 0.4))
                      for s in range(sides)])
        ctr.append(p)
    for i in range(len(pts) - 1):
        mid = (ctr[i] + ctr[i + 1]) / 2
        for s in range(sides):
            s2 = (s + 1) % sides
            _add(tris, (rings[i][s], rings[i + 1][s], rings[i + 1][s2]), (rings[i][s] + rings[i + 1][s2]) / 2 - mid)
            _add(tris, (rings[i][s], rings[i + 1][s2], rings[i][s2]), (rings[i][s] + rings[i + 1][s2]) / 2 - mid)
    for s in range(sides):       # tip cap
        s2 = (s + 1) % sides
        _add(tris, (rings[-1][s], rings[-1][s2], ctr[-1] + (ctr[-1] - ctr[-2])), rings[-1][s] - ctr[-1])
    return tris


def tentacles() -> list[tuple[float, list[tuple]]]:
    """About twenty stiff, evenly spaced tapered tentacles, splayed outward and a little down: (angle, triangles) each."""
    rng = np.random.default_rng(SEED)
    out: list[tuple[float, list[tuple]]] = []
    steps = 6
    for i in range(TENTACLES):
        a = 2 * math.pi * (i + rng.uniform(-0.15, 0.15)) / TENTACLES
        length = TENT_LEN * rng.uniform(0.85, 1.1)
        d = np.array([math.cos(a), math.sin(a), 0.0])
        pts, rad = [], []
        for s_ in range(steps + 1):
            f = s_ / steps
            r = TENT_RADIUS + TENT_SPLAY * length * f ** 1.4
            pts.append(d * r + np.array([0.0, 0.0, BAND_Z0 + 3.0 - length * f * (1.0 - 0.3 * f)]))
            rad.append(TENT_R0 + (TENT_R1 - TENT_R0) * f)
        out.append((a, tube(pts, rad, 5)))
    return out


def long_tentacle() -> tuple[list[np.ndarray], list[tuple]]:
    """The one much longer tentacle: from under the centre, a slow S down and a little to the back. (centreline, triangles)"""
    steps = 22
    pts, rad = [], []
    for s_ in range(steps + 1):
        f = s_ / steps
        pts.append(np.array([22.0 * math.sin(f * 2.6) * f, 18.0 * f * f, BAND_Z0 + 4.0 - LONG_LEN * f]))
        rad.append(LONG_R0 + (LONG_R1 - LONG_R0) * f)
    return pts, tube(pts, rad, 6)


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
    """The jelly bound to its skeleton, the same parts unbound, the skeleton, and the bell (dome and band) alone."""
    dome_t, band_t, ring_t = revolve(dome_profile()), revolve(band_profile()), ring()
    tent_l = tentacles()
    long_pts, long_t = long_tentacle()
    allt = dome_t + band_t + ring_t + [t for _, r in tent_l for t in r] + long_t
    lo, hi = bbox_mm(up(bd.Compound(faces(allt))))
    shift = bd.Location((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -(lo[2] + hi[2]) / 2))
    sx, sy, sz = shift.position.X, shift.position.Y, shift.position.Z

    def fr(p) -> tuple[float, float, float]:
        """A point in the Z-up modelling frame, in the final centred Y-up frame."""
        return (float(p[0]) + sx, float(p[2]) + sy, float(-p[1]) + sz)

    bones = [Bone("root", fr((0.0, 0.0, BELL_Z0 + BELL_H)), fr((0.0, 0.0, BELL_Z0 + BELL_H * 0.4)))]
    for k in range(RIM_BONES):
        a = 2 * math.pi * k / RIM_BONES
        bones.append(Bone(f"rim_{k}", fr((0.5 * BELL_R * math.cos(a), 0.5 * BELL_R * math.sin(a), BELL_Z0 + BELL_H * 0.5)),
                          fr((BAND_R1 * math.cos(a), BAND_R1 * math.sin(a), BELL_Z0)), "root"))
    groups: list[list[list[tuple]]] = [[] for _ in range(TENT_GROUPS)]
    for a, t in tent_l:
        groups[_sector(a, TENT_GROUPS)].append(t)
    for g in range(TENT_GROUPS):
        ga = 2 * math.pi * g / TENT_GROUPS
        top = np.array([TENT_RADIUS * math.cos(ga), TENT_RADIUS * math.sin(ga), BAND_Z0 + 3.0])
        tip = np.array([(TENT_RADIUS + TENT_SPLAY * TENT_LEN) * math.cos(ga), (TENT_RADIUS + TENT_SPLAY * TENT_LEN) * math.sin(ga),
                        BAND_Z0 + 3.0 - 0.72 * TENT_LEN])
        bones += lay_chain(f"tent{g}_", [fr(top), fr(tip)], TENT_BONES, "root")
    bones += lay_chain("long_", [fr(p) for p in long_pts], LONG_BONES, "root")
    skel = Skeleton(bones)

    def parts(bound: bool) -> list[Solid]:
        def mk(tris, role, binding):
            return Solid(up(bd.Compound(faces(tris))).moved(shift), role, binding if bound else None, shading="smooth")

        out = []
        for k in range(RIM_BONES):
            for role, tr in ((BELL, dome_t), (BAND, band_t)):
                out.append(mk([t for t in tr if _tri_sector(t, RIM_BONES) == k], role, Chain(["root", f"rim_{k}"])))
        out.append(mk(ring_t, RING, Chain(["root"])))
        for g in range(TENT_GROUPS):
            out.append(mk([t for r in groups[g] for t in r], BAND, Chain([f"tent{g}_{i}" for i in range(TENT_BONES)])))
        out.append(mk(long_t, BAND, Chain([f"long_{i}" for i in range(LONG_BONES)])))
        return out
    bell_shape = up(bd.Compound(faces(dome_t + band_t))).moved(shift)
    return parts(True), parts(False), skel, bell_shape


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts, static, skel, bell = solids()
    expect_bone_count(skel, SLUG)
    want = 1 + RIM_BONES + TENT_GROUPS * TENT_BONES + LONG_BONES
    expect(len(skel.bones) == want, f"{len(skel.bones)} bones is not the {want} planned")
    blo, bhi = bbox_mm(bell)
    across_x, across_z = bhi[0] - blo[0], bhi[2] - blo[2]
    expect(140.0 <= across_x <= 165.0 and 140.0 <= across_z <= 165.0,
           f"bell {across_x:.0f} x {across_z:.0f} mm across; the arc says about 150")
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(hi[0] - lo[0] <= 215.0 and hi[2] - lo[2] <= 215.0,
           f"tentacles stay within the bell's reach: {hi[0] - lo[0]:.0f} x {hi[2] - lo[2]:.0f} mm")
    tall = hi[1] - lo[1]
    expect(300.0 <= tall <= 450.0, f"{tall:.0f} mm tall; the long tentacle trails well below the bell")
    expect(bhi[1] > hi[1] - 70.0 and bhi[1] > lo[1] + 280.0, "the bell is at the top; the long tentacle hangs below")
    expect(abs(hi[1] + lo[1]) < 1.0 and abs(hi[0] + lo[0]) < 1.0 and abs(hi[2] + lo[2]) < 1.0, "centred on the origin")
    ring_hi = bbox_mm(next(p.shape for p in parts if p.role == RING))[1]
    expect(ring_hi[1] <= bhi[1] + 0.5 and ring_hi[1] > bhi[1] - 25.0, "the blue ring sits in the crown, not above it")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "AtollaJelly", skeleton=skel, smooth_tol_mm=SMOOTH_TOL, smooth_ang=SMOOTH_ANG)
    static_pos = np.concatenate([sf[1] for sf in surfaces(static, smooth_tol_mm=SMOOTH_TOL, smooth_ang=SMOOTH_ANG)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND, static_mm=static_pos)
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("AtollaJelly")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Atolla jelly, 15 cm across: a crimson domed bell on a thicker darker crown band with a blue ring on top, "
                   "about twenty stiff tapered tentacles and one much longer trailing tentacle. Smooth-shaded, rigged (root, rim bones, tentacle chains, a long-tentacle chain), no script.",
        "tags": ["organic", "jelly", "atolla", "jellyfish", "creature", "deep sea", "red"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(tall),
        "mount": "centred on the origin, Y up, front toward +Z; rigged, no behaviour",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    c = [0.0, 0.0, 0.0]
    cams = [
        {"name": "concept_primary", "pos": [0.3, 0.25, 0.55], "look_at": c, "fov": 40.0},
        {"name": "concept_side", "pos": [0.0, 0.0, 1.3], "look_at": c, "ortho": 0.5},
        {"name": "underside", "pos": [0.2, -0.4, 0.45], "look_at": [0.0, 0.05, 0.0], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
