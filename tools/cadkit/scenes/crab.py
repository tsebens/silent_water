"""crab (organics): a static faceted crab about 200 mm across the legs, standing on the floor, claws toward +Z.

Concept #772: assets/models/organics/crab/concept/. A broad oval carapace, an underside plate, two bone claws held
forward (arm segments, palm, fixed and moving finger, built once and mirrored), eight jointed walking legs in two
groups of four (one leg built as a segment chain per slot, mirrored), two eye stalks. Faceted, flat-shaded.
Roles (M28.14, per asset, shell family): crab_carapace (smooth), crab_leg (rust), crab_claw (claws, underside, collars, eye stalks).
Rigged (M20.33): a carapace root, a 4-bone chain per leg, per claw two arm bones, a palm and a moving finger, a bone per
eye stalk; every solid is bound rigidly or along its leg chain. No script, no behaviour.

Frame (the brief's floor frame, not the origin-centred organics default): Y up, the tips of the legs on Y=0, centred on
X, the carapace centred on Z=0, claws toward +Z. Everything is a solid made of ruled lofts of small polygons (nothing is
boolean-unioned): a leg root runs into the carapace and the carapace hides it.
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

SLUG, GROUP = "crab", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
STATIC_TRIANGLES = 1696                         # the unrigged crab, unchanged by the rig
LEG_BONES = 4
EXPECTED_BONES = 1 + 8 * LEG_BONES + 2 * 4 + 2  # carapace, legs, claws (2 arm, palm, finger), eyes = 43
MAX_BIND_MM = 60.0
# the posed review view: front-right legs lifted and swung, right claw raised with its finger open, left claw half raised
POSE = ["legR0_0=0,-25,35", "legR1_0=0,-15,30", "legR2_0=0,15,20", "legR3_0=0,25,15", "legR0_1=0,0,-20",
        "clawR_arm0=-35,0,0", "clawR_finger=0,35,0", "clawL_arm0=-20,0,0", "clawL_finger=0,-20,0"]
SPAN = 200.0                                    # across the legs, X
SHELL, BONE = "crab_leg", "crab_claw"
CARAPACE = "crab_carapace"

CARA_X, CARA_Z, CARA_SIDES = 56.0, 44.0, 16     # carapace semi-axes and facets round it
CARA_RINGS = [(28.0, 0.86), (34.0, 1.0), (46.0, 0.9), (55.0, 0.6), (59.0, 0.28)]    # (height, scale)
UNDER_RINGS = [(20.0, 0.70), (29.5, 0.90)]
# legs, front to back: (root z, splay), the joints are built from LEG_JOINTS scaled by splay in Z
LEGS = [(24.0, 1.0), (8.0, 0.5), (-8.0, -0.5), (-24.0, -1.0)]
# joint chain of a leg on +X, (x, y, dz) where dz is the Z travel from the root times the splay, and radius there
LEG_JOINTS = [(0.0, 36.0, 0.0, 6.4), (16.0, 58.0, 8.0, 5.8), (38.0, 46.0, 24.0, 4.8), (48.0, 26.0, 34.0, 3.8), (52.0, 0.0, 42.0, 1.2)]
COLLAR_K, COLLAR_LEN = 1.4, 3.2
# claw on +X: shoulder, elbow, wrist, palm axis, finger roots and tips (mm)
CLAW_ARM = [((36.0, 36.0, 30.0), 8.5), ((62.0, 34.0, 44.0), 9.0), ((52.0, 30.0, 66.0), 8.0)]
PALM_AXIS = ((50.0, 30.0, 66.0), (36.0, 27.0, 98.0))
PALM_R = (19.0, 15.0)
FINGERS = [((32.0, 22.0, 94.0), (16.0, 16.0, 134.0)), ((32.0, 36.0, 94.0), (19.0, 21.0, 130.0))]    # fixed, moving
FINGER_R0, FINGER_R1 = 9.0, 1.4
EYE = [((16.0, 52.0, 34.0), (17.0, 66.0, 38.0), 2.6), ((17.0, 66.0, 38.0), (17.0, 70.5, 39.0), 3.8)]


def v(*a: float) -> np.ndarray:
    return np.array(a, dtype=float)


def poly(pts: list[np.ndarray]) -> bd.Wire:
    return bd.Wire.make_polygon([bd.Vector(*map(float, p)) for p in pts], close=True)


def basis(axis: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    a = np.cross(axis, v(0, 1, 0))
    if np.linalg.norm(a) < 1e-6:
        a = np.cross(axis, v(1, 0, 0))
    a /= np.linalg.norm(a)
    return a, np.cross(axis, a)


def ring(c: np.ndarray, axis: np.ndarray, r: float, sides: int = 6, sx: float = 1.0, sy: float = 1.0) -> bd.Wire:
    a, b = basis(axis / np.linalg.norm(axis))
    return poly([c + r * (sx * math.cos(2 * math.pi * k / sides) * a + sy * math.sin(2 * math.pi * k / sides) * b)
                 for k in range(sides)])


def seg(p0, p1, r0: float, r1: float, sides: int = 6) -> bd.Shape:
    """A tapered hexagonal prism from p0 to p1 (ruled loft of two rings square to the axis)."""
    p0, p1 = v(*p0), v(*p1)
    return bd.Solid.make_loft([ring(p0, p1 - p0, r0, sides), ring(p1, p1 - p0, r1, sides)], ruled=True)


def dome(rings, sx: float, sz: float, cz: float, sides: int) -> bd.Shape:
    """A faceted dome: ruled loft of horizontal elliptical polygons (height, scale)."""
    ws = [poly([v(sc * sx * math.cos(2 * math.pi * (k + 0.5) / sides), h, cz + sc * sz * math.sin(2 * math.pi * (k + 0.5) / sides))
                for k in range(sides)]) for h, sc in rings]
    return bd.Solid.make_loft(ws, ruled=True)


def mirror(s: bd.Shape) -> bd.Shape:
    return s.mirror(bd.Plane.YZ)


def leg_points(z0: float, splay: float) -> list[np.ndarray]:
    """Joints of a leg on +X. The root sits on the carapace edge at its height, then the chain goes out, up, and down."""
    root_x = CARA_X * 0.9 * math.sqrt(max(0.0, 1.0 - (z0 / CARA_Z) ** 2)) - 3.0
    return [v(root_x + x, y, z0 + dz * splay) for x, y, dz, _ in LEG_JOINTS]


def leg(z0: float, splay: float) -> tuple[bd.Shape, list[bd.Shape]]:
    pts = leg_points(z0, splay)
    radii = [j[3] for j in LEG_JOINTS]
    segs = [seg(pts[i], pts[i + 1], radii[i], radii[i + 1]) for i in range(len(pts) - 1)]
    collars = []
    for i in range(1, len(pts) - 1):
        t = (pts[i + 1] - pts[i - 1])
        t = t / np.linalg.norm(t)
        collars.append(seg(pts[i] - t * COLLAR_LEN / 2, pts[i] + t * COLLAR_LEN / 2, radii[i] * COLLAR_K, radii[i] * COLLAR_K))
    return bd.Compound(segs), collars


def claw_parts() -> dict[str, bd.Shape]:
    """The claw's solids by what carries them: arm (both segments), palm, fixed finger, moving finger."""
    arm = bd.Compound([seg(CLAW_ARM[i][0], CLAW_ARM[i + 1][0], CLAW_ARM[i][1], CLAW_ARM[i + 1][1]) for i in range(len(CLAW_ARM) - 1)])
    p0, p1 = v(*PALM_AXIS[0]), v(*PALM_AXIS[1])
    ax = p1 - p0
    prof = [(0.0, 0.55), (0.3, 1.0), (0.75, 1.0), (1.0, 0.7)]
    palm = bd.Solid.make_loft([ring(p0 + ax * t, ax, 1.0, 8, sx=PALM_R[0] * f, sy=PALM_R[1] * f) for t, f in prof], ruled=True)
    return {"arm": arm, "palm": palm, "fixed": seg(*FINGERS[0], FINGER_R0, FINGER_R1), "moving": seg(*FINGERS[1], FINGER_R0, FINGER_R1)}


def side_name(sgn: int) -> str:
    return "R" if sgn > 0 else "L"


def leg_names(sgn: int, k: int) -> list[str]:
    return [f"leg{side_name(sgn)}{k}_{i}" for i in range(LEG_BONES)]


def skeleton(drop: float) -> Skeleton:
    """`carapace` (root); per leg a 4-bone chain with a bone per segment, head at each joint; per claw two arm bones, a palm
    and a moving finger hinged at the palm's finger root; an eye bone per stalk. Coordinates are lowered by `drop`."""
    def at(p, sgn: int = 1) -> tuple[float, float, float]:
        return (float(sgn * p[0]), float(p[1] - drop), float(p[2]))
    bones = [Bone("carapace", (0.0, 28.0 - drop, 0.0), (0.0, 59.0 - drop, 0.0))]
    for sgn in (1, -1):
        for k, (z0, splay) in enumerate(LEGS):
            pts = leg_points(z0, splay)
            for i, n in enumerate(leg_names(sgn, k)):
                bones.append(Bone(n, at(pts[i], sgn), at(pts[i + 1], sgn), "carapace" if i == 0 else leg_names(sgn, k)[i - 1]))
        c = f"claw{side_name(sgn)}"
        bones += [Bone(f"{c}_arm0", at(CLAW_ARM[0][0], sgn), at(CLAW_ARM[1][0], sgn), "carapace"),
                  Bone(f"{c}_arm1", at(CLAW_ARM[1][0], sgn), at(PALM_AXIS[0], sgn), f"{c}_arm0"),
                  Bone(f"{c}_palm", at(PALM_AXIS[0], sgn), at(PALM_AXIS[1], sgn), f"{c}_arm1"),
                  Bone(f"{c}_finger", at(FINGERS[1][0], sgn), at(FINGERS[1][1], sgn), f"{c}_palm")]
        bones.append(Bone(f"eye{side_name(sgn)}", at(EYE[0][0], sgn), at(EYE[1][1], sgn), "carapace"))
    return Skeleton(bones)


def solids() -> tuple[list[Solid], list[Solid], Skeleton, dict]:
    """(bound solids, the same unbound, skeleton, info). Shell: carapace and legs; bone: underside, collars, claws, eyes."""
    carapace = dome(CARA_RINGS, CARA_X, CARA_Z, 0.0, CARA_SIDES)
    under = dome(UNDER_RINGS, CARA_X, CARA_Z, 0.0, CARA_SIDES)
    legs: list[tuple[bd.Shape, int, int]] = []      # (solid, side, slot)
    collars: list[tuple[bd.Shape, int, int]] = []
    for k, (z0, splay) in enumerate(LEGS):
        s, c = leg(z0, splay)
        legs += [(s, 1, k), (mirror(s), -1, k)]
        collars += [(x, 1, k) for x in c] + [(mirror(x), -1, k) for x in c]
    parts = claw_parts()
    claws = [(parts, 1), ({n: mirror(x) for n, x in parts.items()}, -1)]
    eyes = []
    for sgn in (1, -1):
        stalks = [seg(a, b, r, r * 0.9) for a, b, r in EYE]
        eyes.append((bd.Compound(stalks if sgn > 0 else [mirror(x) for x in stalks]), sgn))

    claw_shapes = [x for c, _ in claws for x in c.values()]
    allsh = bd.Compound([carapace, under] + [x[0] for x in legs + collars] + claw_shapes + [e for e, _ in eyes])
    lo, hi = bbox_mm(allsh)
    drop = lo[1]                                    # lift or sink so the tips stand on Y=0
    move = lambda s: s.moved(bd.Location((0, -drop, 0)))
    lo, hi = bbox_mm(move(allsh))
    carapace, under = move(carapace), move(under)

    expect(abs(lo[1]) <= 0.5, f"min Y {lo[1]:.2f}: the crab stands on the floor")
    expect(abs(hi[0] - lo[0] - SPAN) <= 0.1 * SPAN, f"{hi[0] - lo[0]:.1f} mm across the legs; the brief says {SPAN:.0f} +/-10%")
    expect(abs(hi[0] + lo[0]) <= 0.5, f"left-right symmetry: x {lo[0]:.1f}..{hi[0]:.1f}")
    cl_hi = max(bbox_mm(move(c))[1][2] for c in claw_shapes)
    car_hi = bbox_mm(carapace)[1][2]
    expect(cl_hi > car_hi + 20.0, f"claws reach +Z to {cl_hi:.0f} mm, past the carapace at {car_hi:.0f}")
    expect(len(legs) == 8 and len(claws) == 2, f"{len(legs)} legs and {len(claws)} claws; the brief says 8 and 2")
    for side in (1, -1):
        n = sum(1 for s, _, _ in legs if (bbox_mm(s)[0][0] + bbox_mm(s)[1][0]) * side > 0)
        expect(n == 4, f"{n} legs on the {'+' if side > 0 else '-'}X side; the brief says 4")
    for s in [x[0] for x in legs + collars] + claw_shapes + [e for e, _ in eyes]:
        expect(s.is_valid and s.volume > 0.0, "every part is a valid solid")
    # no leg or claw tip inside the carapace volume
    for z0, splay in LEGS:
        for sgn in (1, -1):
            p = leg_points(z0, splay)[-1]
            expect(not carapace.is_inside(bd.Vector(sgn * p[0], p[1] - drop, p[2])), f"leg tip at z {p[2]:.0f} is inside the carapace")
    for a, b in FINGERS:
        for sgn in (1, -1):
            expect(not carapace.is_inside(bd.Vector(sgn * b[0], b[1] - drop, b[2])), "a claw tip is inside the carapace")
    expect(-90.0 < lo[2] < -40.0, f"back legs reach z {lo[2]:.0f}")

    skel = skeleton(drop)
    expect(len(skel.bones) == EXPECTED_BONES, f"{len(skel.bones)} bones, expected {EXPECTED_BONES}")
    for sgn in (1, -1):
        for k in range(len(LEGS)):
            names = leg_names(sgn, k)
            expect(len(names) == LEG_BONES and all(n in skel.names() for n in names), f"leg {side_name(sgn)}{k} has {LEG_BONES} bones")
            expect(skel.bone(names[0]).parent == "carapace" and all(skel.bone(names[i]).parent == names[i - 1] for i in range(1, LEG_BONES)),
                   f"leg {side_name(sgn)}{k} is one chain from the carapace")
    tip = skel.bone(leg_names(1, 0)[-1]).tail
    expect(abs(tip[1]) <= 0.5, f"leg chain ends on the floor, y {tip[1]:.2f}")

    items: list[tuple[bd.Shape, str, object]] = [(carapace, CARAPACE, Rigid("carapace")), (under, BONE, Rigid("carapace"))]
    for s, sgn, k in legs:
        items.append((move(s), SHELL, Chain(leg_names(sgn, k))))
    for s, sgn, k in collars:
        items.append((move(s), BONE, Chain(leg_names(sgn, k))))
    for c, sgn in claws:
        n = f"claw{side_name(sgn)}"
        items += [(move(c["arm"]), BONE, Chain([f"{n}_arm0", f"{n}_arm1"])), (move(c["palm"]), BONE, Rigid(f"{n}_palm")),
                  (move(c["fixed"]), BONE, Rigid(f"{n}_palm")), (move(c["moving"]), BONE, Rigid(f"{n}_finger"))]
    for e, sgn in eyes:
        items.append((move(e), BONE, Rigid(f"eye{side_name(sgn)}")))
    shade = lambda r: "smooth" if r == CARAPACE else "flat"     # the carapace is smooth; legs, claws and underside stay crisp
    return ([Solid(s, r, b, shading=shade(r)) for s, r, b in items], [Solid(s, r, shading=shade(r)) for s, r, _ in items], skel,
            {"bbox": (lo, hi), "legs": len(legs), "claws": len(claws)})


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    bound, static, skel, info = solids()
    expect_bone_count(skel, SLUG)
    rep = export_solids_glb(bound, d / f"{SLUG}.glb", "Crab", skeleton=skel)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris == STATIC_TRIANGLES, f"{tris} triangles; the static crab has {STATIC_TRIANGLES}")
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the arc allows {MAX_TRIANGLES}")
    s = Scene("Crab")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    lo, hi = info["bbox"]
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": f"Crab, about 20 cm across the legs, claws toward +Z: a rust faceted carapace, {info['legs']} jointed walking legs, "
                   f"{info['claws']} bone claws, a bone underside plate and two eye stalks. Rigged: a carapace root, a 4-bone chain "
                   f"per leg (leg<R|L><0-3>_<0-3>, front to back), per claw two arm bones, a palm and a moving finger "
                   f"(claw<R|L>_arm0, _arm1, _palm, _finger) and an eye bone each (eyeR, eyeL). No script.",
        "tags": ["organic", "crab", "creature", "rigged", "claws", "legs"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0], 1), round(hi[2] - lo[2], 1)],
        "stand_out_mm": round(hi[1], 1),
        "mount": "stands on Y=0, centred on X, carapace centred on Z=0; claws toward +Z",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the five concept viewpoints (primary three-quarter from the front left, above)."""
    c = [0.0, 0.025, 0.03]
    cams = [
        {"name": "concept_primary", "pos": [-0.2, 0.17, 0.3], "look_at": c, "fov": 40.0},
        {"name": "concept_front", "pos": [0.0, 0.03, 1.5], "look_at": c, "ortho": 0.3},
        {"name": "concept_side", "pos": [-1.5, 0.03, 0.02], "look_at": c, "ortho": 0.3},
        {"name": "concept_top", "pos": [0.0, 1.5, 0.0001], "look_at": [0.0, 0.0, 0.02], "ortho": 0.3},
        {"name": "concept_bottom", "pos": [0.0, -1.5, 0.0001], "look_at": [0.0, 0.0, 0.02], "ortho": 0.3},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
