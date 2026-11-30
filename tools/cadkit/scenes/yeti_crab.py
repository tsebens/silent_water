"""yeti_crab: a static yeti crab about 150 mm long (organics, M27). Concept #1255, arc #1517, docs/asset_process.md section 11.

Brief: a smooth white eyeless carapace, a curled abdomen ending in a tail fan, three walking legs a side and two long arms
ending in claws, the arms covered in dense pale bristles (short tapered spines). Smooth-shaded where organic, crisp (flat)
where it has edges: the bristles.

Rigged (M27.37): the bones CrabModifier expects (see `raw_skeleton`): a `carapace` root (body, abdomen and tail), a 4-bone chain
per leg, per arm `arm0`, `arm1`, `palm` and a moving `finger`, bristles bound to the bone of their arm segment, no eye bones.

Frame: Y up, front (the claws) toward +Z, the legs' tips on Y=0, the bounds centred on X and Z. Everything is a small ruled
loft that runs into its neighbour (nothing is boolean-unioned). Roles, all existing, no new swatch: fish_white (carapace,
abdomen, legs), creature_bone (arms, claws, bristles). No script.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton
from cadkit.skin_checks import check_skinned_glb, expect_bone_count

SLUG, GROUP = "yeti_crab", "organics"
USES: list[str] = []
LENGTH = 150.0                 # overall Z extent, mm (claw tips to tail fan)
TOL = 0.10
BUDGET = 8000
EXPECTED_BONES = 1 + 6 * 4 + 2 * 4       # carapace, six 4-bone legs, two arms of four (arm0, arm1, palm, finger); no eyes
MAX_BIND_MM = 100.0                      # the abdomen and tail are rigid to the carapace and reach back from it
SHELL, BRISTLE = "fish_white", "creature_bone"
CREASE = 50.0

LEG_SLOTS = [(14.0, 12.0), (2.0, 2.0), (-10.0, -12.0)]      # (root z, Z travel of the leg), front to back
LEG_R = [2.6, 2.2, 1.8, 1.1, 0.4]
# arm on +X: shoulder, elbow, wrist, palm end (x, y, z) and the radius at each
ARM = [((13.0, 28.0, 22.0), 7.5), ((30.0, 30.0, 46.0), 10.5), ((36.0, 22.0, 74.0), 12.0), ((36.0, 18.0, 98.0), 11.0)]
FINGERS = [((36.0, 13.0, 96.0), (32.0, 8.0, 114.0)), ((36.0, 24.0, 96.0), (31.0, 20.0, 112.0))]    # fixed, moving
FINGER_R0, FINGER_R1 = 3.2, 0.5
SPINE_LEN, SPINE_R = 9.0, 1.7
SPINE_RINGS, SPINE_AROUND = [8, 9, 8], 9                    # rings along each arm segment, spines per ring


def v(*a: float) -> np.ndarray:
    return np.array(a, dtype=float)


def unit(a: np.ndarray) -> np.ndarray:
    return a / np.linalg.norm(a)


def poly(pts: list[np.ndarray]) -> bd.Wire:
    return bd.Wire.make_polygon([bd.Vector(*map(float, p)) for p in pts], close=True)


def basis(axis: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    t = unit(axis)
    a = np.cross(t, v(0, 1, 0))
    if np.linalg.norm(a) < 1e-6:
        a = np.cross(t, v(1, 0, 0))
    a = unit(a)
    return a, np.cross(t, a)


def ring(c: np.ndarray, axis: np.ndarray, r: float, sides: int = 8, sx: float = 1.0, sy: float = 1.0) -> bd.Wire:
    a, b = basis(axis)
    return poly([c + r * (sx * math.cos(2 * math.pi * k / sides) * a + sy * math.sin(2 * math.pi * k / sides) * b) for k in range(sides)])


def seg(p0, p1, r0: float, r1: float, sides: int = 8) -> bd.Shape:
    p0, p1 = v(*p0), v(*p1)
    return bd.Solid.make_loft([ring(p0, p1 - p0, r0, sides), ring(p1, p1 - p0, r1, sides)], ruled=True)


def ellipsoid(c, sx: float, sy: float, sz: float, sides: int = 14) -> bd.Shape:
    ws = []
    for lat in (-78, -55, -28, 0, 28, 55, 78):
        s, h = math.cos(math.radians(lat)), math.sin(math.radians(lat))
        ws.append(poly([v(c[0] + sx * s * math.cos(2 * math.pi * (k + 0.5) / sides), c[1] + sy * h,
                          c[2] + sz * s * math.sin(2 * math.pi * (k + 0.5) / sides)) for k in range(sides)]))
    return bd.Solid.make_loft(ws, ruled=True)


def mirror(s: bd.Shape) -> bd.Shape:
    return s.mirror(bd.Plane.YZ)


def abdomen() -> tuple[list[bd.Shape], np.ndarray]:
    """Segments along a curl in the YZ plane: out the back of the carapace, round and under it. Returns the solids and the end."""
    cy, cz, big_r = 20.0, -30.0, 13.0
    angles = list(range(20, 231, 30))
    pts = [v(0.0, cy + big_r * math.cos(math.radians(a)), cz - big_r * math.sin(math.radians(a))) for a in angles]
    radii = [7.5, 7.5, 7.0, 6.5, 5.8, 5.0, 4.2, 3.6]
    out: list[bd.Shape] = []
    for i in range(len(pts) - 1):
        out.append(seg(pts[i], pts[i + 1], radii[i], radii[i + 1], 10))
    end = pts[-1]
    tan = unit(pts[-1] - pts[-2])
    # tail fan: a flat plate lying across the last segment's axis
    fan_c = end + tan * 4.0
    out.append(ellipsoid(fan_c, 9.0, 1.4, 6.5, 10))
    return out, fan_c


def leg_points(z0: float, dz: float) -> list[np.ndarray]:
    """Five joints of a leg on +X: hip, three more, the foot tip on Y=0. The fourth joint is placed so that CrabModifier's rest
    foot (past it along the shin by CrabTuning.tip_follow) lands on the tip."""
    return [v(14.0, 25.0, z0), v(32.0, 38.0, z0 + dz * 0.35), v(44.0, 24.0, z0 + dz * 0.7), v(49.0, 11.0, z0 + dz * 0.88), v(52.0, 0.0, z0 + dz)]


def leg_solids(z0: float, dz: float) -> list[bd.Shape]:
    p = leg_points(z0, dz)
    return [seg(p[i], p[i + 1], LEG_R[i], LEG_R[i + 1], 6) for i in range(4)]


def arm_solids() -> tuple[list[bd.Shape], list[list[bd.Shape]], list[bd.Shape]]:
    """(the three arm segments, the bristles of each segment, the fixed and moving fingers) of the +X arm."""
    segs: list[bd.Shape] = []
    spines: list[list[bd.Shape]] = []
    for i in range(len(ARM) - 1):
        (p0, r0), (p1, r1) = ARM[i], ARM[i + 1]
        segs.append(seg(p0, p1, r0, r1, 10))
        p0, p1 = v(*p0), v(*p1)
        t = unit(p1 - p0)
        a, b = basis(t)
        n = SPINE_RINGS[i]
        sp: list[bd.Shape] = []
        for j in range(n):
            f = (j + 0.6) / n
            r = r0 + (r1 - r0) * f
            c = p0 + (p1 - p0) * f
            for k in range(SPINE_AROUND):
                th = 2 * math.pi * (k + 0.5 * (j % 2)) / SPINE_AROUND
                out = math.cos(th) * a + math.sin(th) * b
                base = c + out * (r - 0.6)
                d = unit(out * 0.75 + t * 0.7)                    # swept toward the claw
                sp.append(seg(base, base + d * SPINE_LEN, SPINE_R, 0.15, 3))
        spines.append(sp)
    fingers = [seg(a, b, FINGER_R0, FINGER_R1, 8) for a, b in FINGERS]
    return segs, spines, fingers


def sd(side: float) -> str:
    return "R" if side > 0 else "L"


def leg_names(side: float, k: int) -> list[str]:
    return [f"leg{sd(side)}{k}_{i}" for i in range(4)]


def parts() -> list[tuple[bd.Shape, str, str, object]]:
    """(shape, role, shading, skin binding), unscaled. The carapace is first."""
    out: list[tuple[bd.Shape, str, str, object]] = []
    body = Rigid("carapace")
    out.append((ellipsoid((0, 27, 0), 20.0, 12.5, 29.0, 16), SHELL, "smooth", body))             # carapace
    out.append((ellipsoid((0, 21, 2), 17.0, 7.0, 25.0, 14), SHELL, "smooth", body))              # underside
    out.append((seg((0, 27, 20), (0, 26, 36), 9.0, 1.6, 8), SHELL, "smooth", body))             # rostrum, eyeless
    ab, fan = abdomen()
    out += [(x, SHELL, "smooth", body) for x in ab]
    for z0, dz in LEG_SLOTS:
        k = LEG_SLOTS.index((z0, dz))
        for x in leg_solids(z0, dz):
            out += [(x, SHELL, "smooth", Chain(leg_names(1.0, k))), (mirror(x), SHELL, "smooth", Chain(leg_names(-1.0, k)))]
    segs, spines, fingers = arm_solids()
    for side, m in ((1.0, lambda x: x), (-1.0, mirror)):
        n = f"claw{sd(side)}"
        bone = [f"{n}_arm0", f"{n}_arm1", f"{n}_palm"]
        arm = Chain(bone[:2])
        out += [(m(segs[0]), BRISTLE, "smooth", arm), (m(segs[1]), BRISTLE, "smooth", arm), (m(segs[2]), BRISTLE, "smooth", Rigid(bone[2])),
                (m(fingers[0]), BRISTLE, "smooth", Rigid(bone[2])), (m(fingers[1]), BRISTLE, "smooth", Rigid(f"{n}_finger"))]
        out += [(m(bd.Compound(sp)), BRISTLE, "flat", Rigid(b)) for sp, b in zip(spines, bone)]
    return out


def raw_skeleton() -> list[tuple[str, np.ndarray, np.ndarray, str | None]]:
    """(name, head, tail, parent) in the unscaled model frame."""
    bones: list[tuple[str, np.ndarray, np.ndarray, str | None]] = [("carapace", v(0, 27, 0), v(0, 27, 20), None)]
    for side in (1.0, -1.0):
        def S(p: np.ndarray) -> np.ndarray:
            return v(side * p[0], p[1], p[2])
        for k, (z0, dz) in enumerate(LEG_SLOTS):
            pts, names = leg_points(z0, dz), leg_names(side, k)
            for i, n in enumerate(names):
                bones.append((n, S(pts[i]), S(pts[i + 1]), "carapace" if i == 0 else names[i - 1]))
        n = f"claw{sd(side)}"
        a = [v(*p) for p, _ in ARM]
        bones += [(f"{n}_arm0", S(a[0]), S(a[1]), "carapace"), (f"{n}_arm1", S(a[1]), S(a[2]), f"{n}_arm0"),
                  (f"{n}_palm", S(a[2]), S(a[3]), f"{n}_arm1"), (f"{n}_finger", S(v(*FINGERS[1][0])), S(v(*FINGERS[1][1])), f"{n}_palm")]
    return bones


def solids() -> tuple[list[Solid], list[Solid], Skeleton]:
    """(bound solids, the same unbound, skeleton), scaled to LENGTH and standing on Y=0, centred on X and Z."""
    ps = parts()
    lo = [min(bbox_mm(s)[0][i] for s, _, _, _ in ps) for i in range(3)]
    hi = [max(bbox_mm(s)[1][i] for s, _, _, _ in ps) for i in range(3)]
    k = LENGTH / (hi[2] - lo[2])
    ps = [(s.scale(k), r, sh, b) for s, r, sh, b in ps]
    lo = [min(bbox_mm(s)[0][i] for s, _, _, _ in ps) for i in range(3)]
    hi = [max(bbox_mm(s)[1][i] for s, _, _, _ in ps) for i in range(3)]
    off = v(-(lo[0] + hi[0]) / 2, -lo[1], -(lo[2] + hi[2]) / 2)
    mv = bd.Location(tuple(float(x) for x in off))

    def T(p: np.ndarray) -> tuple[float, float, float]:
        q = p * k + off
        return (float(q[0]), float(q[1]), float(q[2]))

    skel = Skeleton([Bone(n, T(h), T(t), par) for n, h, t, par in raw_skeleton()])

    def make(s, r, sh, b=None) -> Solid:
        kw = dict(shading="smooth", crease_deg=CREASE) if sh == "smooth" else {}
        return Solid(s.moved(mv), r, b, **kw)
    return [make(s, r, sh, b) for s, r, sh, b in ps], [make(s, r, sh) for s, r, sh, _ in ps], skel


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sol, static, skel = solids()
    lo = [min(bbox_mm(s.shape)[0][i] for s in sol) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in sol) for i in range(3)]
    expect(abs(lo[1]) < 0.01, f"base on Y=0, not {lo[1]:.2f} mm")
    expect(abs(hi[2] - lo[2] - LENGTH) <= TOL * LENGTH, f"{hi[2] - lo[2]:.0f} mm long; the brief says {LENGTH:.0f} mm +/- 10 %")
    expect(abs(lo[0] + hi[0]) < 0.5 and abs(lo[2] + hi[2]) < 0.5, "frame centred on X and Z")
    expect(hi[1] < 0.6 * LENGTH, f"{hi[1]:.0f} mm tall is out of proportion")
    for s in sol:
        expect(s.shape.is_valid and s.shape.volume > 0.0, "every part is a valid solid")
    carapace = sol[0]
    car_hi = bbox_mm(carapace.shape)[1][2]
    claw_hi = hi[2]
    expect(claw_hi > car_hi + 30.0, f"the arms reach +Z to {claw_hi:.0f} mm, past the carapace at {car_hi:.0f}")
    expect(lo[2] < bbox_mm(carapace.shape)[0][2], "the abdomen and tail reach behind the carapace (front toward +Z)")
    expect(len(skel.bones) == EXPECTED_BONES, f"{len(skel.bones)} bones, expected {EXPECTED_BONES}")
    expect_bone_count(skel, SLUG)
    expect(not any(n.startswith("eye") for n in skel.names()), "the yeti crab has no eyes, so no eye bones")
    for sgn in (1.0, -1.0):
        for k in range(len(LEG_SLOTS)):
            names = leg_names(sgn, k)
            expect(skel.bone(names[0]).parent == "carapace" and all(skel.bone(names[i]).parent == names[i - 1] for i in range(1, 4)),
                   f"leg {sd(sgn)}{k} is one chain from the carapace")
            expect(abs(skel.bone(names[-1]).tail[1]) <= 0.5, f"leg {sd(sgn)}{k} ends on the floor")
    rep = export_solids_glb(sol, d / f"{SLUG}.glb", "YetiCrab", skeleton=skel)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris <= BUDGET, f"{tris} triangles; the budget is {BUDGET}")
    s = Scene("YetiCrab")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Yeti crab, 15 cm long: a smooth white eyeless carapace, a curled abdomen with a tail fan, three walking legs "
                   "a side, and two long bristled arms (short tapered spines) ending in claws, toward +Z. Smooth-shaded where "
                   "organic. Rigged: a carapace root (body, abdomen, tail), a 4-bone chain per leg (leg<R|L><0-2>_<0-3>, front to "
                   "back), per arm two arm bones, a palm and a moving finger (claw<R|L>_arm0, _arm1, _palm, _finger; the bristles "
                   "follow their arm bone) and no eye bones. No script.",
        "tags": ["organic", "crab", "yeti_crab", "creature", "rigged", "bristles", "claws"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0], 1), round(hi[2] - lo[2], 1)],
        "stand_out_mm": round(hi[1], 1),
        "mount": "legs on Y=0, centred on X/Z at the origin, front (claws) toward +Z; no behaviour",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    c = [0.0, 0.03, 0.0]
    cams = [
        {"name": "concept_primary", "pos": [0.14, 0.12, 0.2], "look_at": c, "fov": 35.0},
        {"name": "concept_side", "pos": [0.3, 0.05, 0.0], "look_at": c, "ortho": 0.17},
        {"name": "front", "pos": [0.0, 0.05, 0.3], "look_at": c, "ortho": 0.17},
        {"name": "top", "pos": [0.0, 0.3, 0.001], "look_at": [0, 0, 0], "ortho": 0.17},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
