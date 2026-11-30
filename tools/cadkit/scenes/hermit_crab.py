"""hermit_crab: a static hermit crab about 100 mm long (organics, M26). Concept #1226, arc #1438, docs/asset_process.md section 11.

Brief: a pale spiral snail shell on its back, a rust-red body, two claws (+X larger), four walking legs and eyes on
stalks poking out of the shell opening. Smooth-shaded.

Frame: Y up, front toward +Z, the legs' tips on Y=0, the bounds centred on X and Z. The shell is one ruled loft along a
logarithmic turbospiral (its apex up and back, its opening forward and down, where the body comes out); everything else
is small ruled lofts that run into the body. Roles, all existing: creature_bone (shell), creature_shell (body, claws,
legs, stalks), octopus_eye (eyes). No new swatch. Rigged (M26.32): the bones CrabModifier expects (see `raw_skeleton`); no script or behaviour.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton
from cadkit.skin_checks import check_skinned_glb, expect_bone_count
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "hermit_crab", "organics"
USES: list[str] = []
EXPECTED_BONES = 1 + 4 * 4 + 2 * 4 + 2     # carapace, four 4-bone legs, two claws of four, two eyes
MAX_BIND_MM = 100.0   # the shell is rigid to the carapace and reaches back and to +X from it

LENGTH = 100.0                 # overall Z extent, mm
TOL = 0.10
BUDGET = 8000
SHELL, BODY, EYE = "creature_bone", "creature_shell", "octopus_eye"
CREASE = 50.0

TURNS, GROWTH_PER_TURN = 2.5, 2.3       # of the shell spiral; tube radius grows by this per turn
TUBE_R0, SPIRAL_K, PITCH_K = 3.6, 0.95, 1.5   # first tube radius; spiral radius / tube radius; axial rise / tube radius
STEP_DEG, SIDES = 12.0, 12
AXIS = (0.0, 0.66, -0.75)                # from the opening toward the apex
OPEN_DIR = (0.0, -0.30, 1.0)             # the way the opening faces
OPENING = np.array([0.0, 23.0, 0.0])     # centre of the opening


def v(*a: float) -> np.ndarray:
    return np.array(a, dtype=float)


def unit(a: np.ndarray) -> np.ndarray:
    return a / np.linalg.norm(a)


def poly(pts: list[np.ndarray]) -> bd.Wire:
    return bd.Wire.make_polygon([bd.Vector(*map(float, p)) for p in pts], close=True)


def ring(c: np.ndarray, axis: np.ndarray, r: float, sides: int = 8, sx: float = 1.0, sy: float = 1.0, ref=(0, 1, 0)) -> bd.Wire:
    t = unit(axis)
    a = np.cross(t, v(*ref))
    if np.linalg.norm(a) < 1e-6:
        a = np.cross(t, v(1, 0, 0))
    a = unit(a)
    b = np.cross(t, a)
    return poly([c + r * (sx * math.cos(2 * math.pi * k / sides) * a + sy * math.sin(2 * math.pi * k / sides) * b) for k in range(sides)])


def seg(p0, p1, r0: float, r1: float, sides: int = 8) -> bd.Shape:
    p0, p1 = v(*p0), v(*p1)
    return bd.Solid.make_loft([ring(p0, p1 - p0, r0, sides), ring(p1, p1 - p0, r1, sides)], ruled=True)


def ellipsoid(c, sx: float, sy: float, sz: float, sides: int = 12) -> bd.Shape:
    ws = []
    for lat in (-75, -45, -15, 15, 45, 75):
        s, h = math.cos(math.radians(lat)), math.sin(math.radians(lat))
        ws.append(poly([v(c[0] + sx * s * math.cos(2 * math.pi * (k + 0.5) / sides), c[1] + sy * h,
                          c[2] + sz * s * math.sin(2 * math.pi * (k + 0.5) / sides)) for k in range(sides)]))
    return bd.Solid.make_loft(ws, ruled=True)


def shell_points() -> tuple[list[np.ndarray], list[float], list[np.ndarray]]:
    """Ring centres, tube radii and tangents of the turbospiral in the world frame, apex first, the opening last."""
    g = math.log(GROWTH_PER_TURN) / (2 * math.pi)
    n = int(TURNS * 360 / STEP_DEG)
    loc, rad = [], []
    for i in range(n + 1):
        th = math.radians(i * STEP_DEG)
        e = math.exp(g * th)
        r = TUBE_R0 * e
        loc.append(v(SPIRAL_K * r * math.cos(th), SPIRAL_K * r * math.sin(th), -PITCH_K * r * 0.5 * (1.0 if True else 0)))
        rad.append(r)
    d = unit(v(*AXIS))
    e1 = unit(np.cross(d, v(1, 0, 0)))
    e2 = np.cross(d, e1)
    tl = [loc[min(i + 1, n)] - loc[max(i - 1, 0)] for i in range(n + 1)]
    best = None
    for deg in range(0, 360, 3):  # turn the spiral about its axis until the opening faces the front
        c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
        a, b = c * e1 + s * e2, -s * e1 + c * e2
        m = np.stack([a, b, d], axis=1)
        score = float(np.dot(unit(m @ tl[-1]), unit(v(*OPEN_DIR))))
        if best is None or score > best[0]:
            best = (score, m)
    m = best[1]
    pts = [m @ p for p in loc]
    off = OPENING - pts[-1]
    pts = [p + off for p in pts]
    return pts, rad, [m @ t for t in tl]


def shell() -> bd.Shape:
    pts, rad, tans = shell_points()
    d = unit(v(*AXIS))
    ws = []
    for i, (p, r, t) in enumerate(zip(pts, rad, tans)):
        flare = 1.0 - (0.35 * (i - (len(pts) - 4)) / 3 if i >= len(pts) - 4 else 0.0)   # taper the rim so the body fills it
        ws.append(ring(p, t, r * flare, SIDES, sx=1.0, sy=0.92, ref=tuple(d)))
    return bd.Solid.make_loft(ws, ruled=True)


def sd(side: float) -> str:
    return "R" if side > 0 else "L"


def claw_pts(s: float, side: float) -> dict[str, np.ndarray]:
    """Joint points of a claw on +X scaled by s about its shoulder, mirrored for side=-1 (unscaled model frame, mm)."""
    sh = v(6.5, 17.0, 17.0)

    def P(x, y, z):
        q = sh + s * v(x, y, z)
        return v(side * q[0], q[1], q[2])

    return {"sh": v(side * sh[0], sh[1], sh[2]), "elbow": P(9, -2, 8), "wrist": P(11, -3, 17), "palm0": P(11, -3, 15), "palm1": P(7, -2, 31),
            "fix0": P(8, -4.2, 29), "fix1": P(4.5, -4.5, 45), "mov0": P(8, 1.6, 29), "mov1": P(3.5, -0.5, 44)}


def claw(s: float, side: float) -> list[tuple[bd.Shape, str, object]]:
    """A claw: two arm segments (one chain), a palm with its fixed finger, and the moving finger."""
    q = claw_pts(s, side)
    p0, p1 = q["palm0"], q["palm1"]
    ax = p1 - p0
    palm = bd.Solid.make_loft(
        [ring(p0 + ax * t, ax, 1.0, 10, sx=7.0 * s * f, sy=5.2 * s * f) for t, f in [(0.0, 0.55), (0.3, 1.0), (0.75, 1.0), (1.0, 0.75)]], ruled=True)
    n = f"claw{sd(side)}"
    arm = Chain([f"{n}_arm0", f"{n}_arm1"])
    return [(seg(q["sh"], q["elbow"], 3.8 * s, 3.4 * s), BODY, arm), (seg(q["elbow"], q["wrist"], 3.4 * s, 3.1 * s), BODY, arm),
            (palm, BODY, Rigid(f"{n}_palm")), (seg(q["fix0"], q["fix1"], 3.6 * s, 0.8 * s), BODY, Rigid(f"{n}_palm")),
            (seg(q["mov0"], q["mov1"], 3.4 * s, 0.7 * s), BODY, Rigid(f"{n}_finger"))]


def leg_points(side: float, z0: float, dz: float) -> list[np.ndarray]:
    """Five joints of a leg (hip, three more, the foot tip on Y=0), unscaled. The tip lies where CrabModifier puts the rest
    foot: past the fourth joint along the shin, 0.4 in X and 0.8 in Z (CrabTuning.tip_follow)."""
    q = [v(7.0, 17.0, z0), v(17.0, 23.0, z0 + dz * 0.25), v(27.0, 8.0, z0 + dz * 0.5), v(35.0, -8.0, z0 + dz * 0.78)]
    tip = v(q[3][0] + 0.4 * (q[3][0] - q[2][0]), FLOOR, q[3][2] + 0.8 * (q[3][2] - q[2][2]))
    return [v(side * p[0], p[1], p[2]) for p in q + [tip]]


FLOOR = -18.0     # the shell's turbospiral dips this far below the hips' Y=0 datum; the leg tips reach the same level
LEG_R = [4.4, 3.9, 3.4, 2.7, 0.3]
LEG_SLOTS = [(14.0, 12.0), (5.0, -2.0)]          # (root z, Z travel), front to back
STALK = [(4.0, 25.0, 15.0), (5.0, 34.0, 20.0)]
BALL_C = (5.0, 35.2, 20.5)


def leg_names(side: float, k: int) -> list[str]:
    return [f"leg{sd(side)}{k}_{i}" for i in range(4)]


def parts() -> list[tuple[bd.Shape, str, object]]:
    out: list[tuple[bd.Shape, str, object]] = [(shell(), SHELL, Rigid("carapace"))]
    out.append((ellipsoid((0, 18, 9), 11.0, 9.5, 14.0), BODY, Rigid("carapace")))
    out.append((ellipsoid((0, 23, 3), 13.0, 12.0, 12.0), BODY, Rigid("carapace")))      # the part going into the opening
    out += claw(1.0, 1.0) + claw(0.68, -1.0)
    for side in (1.0, -1.0):
        for k, (z0, dz) in enumerate(LEG_SLOTS):
            pts = leg_points(side, z0, dz)
            ch = Chain(leg_names(side, k))
            out += [(seg(pts[i], pts[i + 1], LEG_R[i], LEG_R[i + 1], 7), BODY, ch) for i in range(4)]
        e = Rigid(f"eye{sd(side)}")
        out.append((seg((side * STALK[0][0], STALK[0][1], STALK[0][2]), (side * STALK[1][0], STALK[1][1], STALK[1][2]), 1.5, 1.3, 6), BODY, e))
        out.append((ellipsoid((side * BALL_C[0], BALL_C[1], BALL_C[2]), 2.5, 2.8, 2.5, 8), EYE, e))
    return out


def raw_skeleton() -> list[tuple[str, np.ndarray, np.ndarray, str | None]]:
    """(name, head, tail, parent) in the unscaled model frame."""
    bones: list[tuple[str, np.ndarray, np.ndarray, str | None]] = [("carapace", v(0, 18, 9), v(0, 23, 3), None)]
    for side, s in ((1.0, 1.0), (-1.0, 0.68)):
        for k, (z0, dz) in enumerate(LEG_SLOTS):
            pts, names = leg_points(side, z0, dz), leg_names(side, k)
            for i, n in enumerate(names):
                bones.append((n, pts[i], pts[i + 1], "carapace" if i == 0 else names[i - 1]))
        q, n = claw_pts(s, side), f"claw{sd(side)}"
        bones += [(f"{n}_arm0", q["sh"], q["elbow"], "carapace"), (f"{n}_arm1", q["elbow"], q["palm0"], f"{n}_arm0"),
                  (f"{n}_palm", q["palm0"], q["palm1"], f"{n}_arm1"), (f"{n}_finger", q["mov0"], q["mov1"], f"{n}_palm")]
        bones.append((f"eye{sd(side)}", v(side * STALK[0][0], *STALK[0][1:]), v(side * BALL_C[0], BALL_C[1] + 2.0, BALL_C[2]), "carapace"))
    return bones


def solids() -> tuple[list[Solid], list[Solid], Skeleton]:
    """(bound solids, the same unbound, skeleton), scaled to LENGTH and standing on Y=0, centred on X and Z."""
    ps = parts()
    lo = [min(bbox_mm(s)[0][i] for s, _, _ in ps) for i in range(3)]
    hi = [max(bbox_mm(s)[1][i] for s, _, _ in ps) for i in range(3)]
    k = LENGTH / (hi[2] - lo[2])
    ps = [(s.scale(k), r, b) for s, r, b in ps]
    lo = [min(bbox_mm(s)[0][i] for s, _, _ in ps) for i in range(3)]
    hi = [max(bbox_mm(s)[1][i] for s, _, _ in ps) for i in range(3)]
    off = v(-(lo[0] + hi[0]) / 2, -lo[1], -(lo[2] + hi[2]) / 2)
    mv = bd.Location(tuple(float(x) for x in off))

    def T(p: np.ndarray) -> tuple[float, float, float]:
        q = p * k + off
        return (float(q[0]), float(q[1]), float(q[2]))

    skel = Skeleton([Bone(n, T(h), T(t), par) for n, h, t, par in raw_skeleton()])
    kw = dict(shading="smooth", crease_deg=CREASE)
    return ([Solid(s.moved(mv), r, b, **kw) for s, r, b in ps], [Solid(s.moved(mv), r, **kw) for s, r, _ in ps], skel)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sol, static, skel = solids()
    lo = [min(bbox_mm(s.shape)[0][i] for s in sol) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in sol) for i in range(3)]
    expect(abs(lo[1]) < 0.01, f"base on Y=0, not {lo[1]:.2f} mm")
    expect(abs(hi[2] - lo[2] - LENGTH) <= TOL * LENGTH, f"{hi[2] - lo[2]:.0f} mm long; the brief says {LENGTH:.0f} mm +/- 10 %")
    expect(abs(lo[0] + hi[0]) < 0.5 and abs(lo[2] + hi[2]) < 0.5, "frame centred on X and Z")
    expect(hi[1] < 1.1 * LENGTH, f"{hi[1]:.0f} mm tall is out of proportion")
    claws = [s for s in sol if s.role == BODY]
    for s in sol:
        expect(s.shape.is_valid and s.shape.volume > 0.0, "every part is a valid solid")
    shell_s = next(s for s in sol if s.role == SHELL)
    sb = bbox_mm(shell_s.shape)
    expect(sb[0][2] < 0.0 and sb[1][1] > 0.6 * hi[1], "the shell sits back and high on the crab")
    expect(max(bbox_mm(s.shape)[1][2] for s in claws) > sb[1][2] + 20.0, "the claws and body face +Z, in front of the shell")
    expect(len(skel.bones) == EXPECTED_BONES, f"{len(skel.bones)} bones, expected {EXPECTED_BONES}")
    expect_bone_count(skel, SLUG)
    for sgn in (1.0, -1.0):
        for k in range(2):
            names = leg_names(sgn, k)
            expect(skel.bone(names[0]).parent == "carapace" and all(skel.bone(names[i]).parent == names[i - 1] for i in range(1, 4)),
                   f"leg {sd(sgn)}{k} is one chain from the carapace")
            expect(abs(skel.bone(names[-1]).tail[1]) <= 0.5, f"leg {sd(sgn)}{k} ends on the floor")
    rep = export_solids_glb(sol, d / f"{SLUG}.glb", "HermitCrab", skeleton=skel)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris <= BUDGET, f"{tris} triangles; the budget is {BUDGET}")
    s = Scene("HermitCrab")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d, hi)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Hermit crab, 10 cm: a pale spiral snail shell on its back, a rust-red body, two claws (+X larger), four "
                   "walking legs and eyes on stalks at the shell opening. Smooth-shaded. Rigged: a carapace root (body and shell), a "
                   "4-bone chain per leg (leg<R|L><0-1>_<0-3>, front to back), per claw two arm bones, a palm and a moving "
                   "finger (claw<R|L>_arm0, _arm1, _palm, _finger; +X larger) and an eye bone each (eyeR, eyeL). No script.",
        "tags": ["organic", "crab", "hermit_crab", "creature", "rigged", "shell"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0], 1), round(hi[2] - lo[2], 1)],
        "stand_out_mm": round(hi[1], 1),
        "mount": "legs on Y=0, centred on X/Z at the origin, front (claws) toward +Z; no behaviour",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d, hi) -> None:
    c = [0.0, 0.03, 0.0]
    cams = [
        {"name": "concept_primary", "pos": [0.12, 0.08, 0.14], "look_at": c, "fov": 35.0},
        {"name": "concept_front", "pos": [0.1, 0.07, 0.15], "look_at": c, "fov": 35.0},
        {"name": "concept_side", "pos": [0.25, 0.06, 0.0], "look_at": c, "ortho": 0.12},
        {"name": "front", "pos": [0.0, 0.05, 0.28], "look_at": c, "ortho": 0.12},
        {"name": "top", "pos": [0.0, 0.3, 0.001], "look_at": [0, 0, 0], "ortho": 0.12},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
