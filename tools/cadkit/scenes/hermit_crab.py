"""hermit_crab: a static hermit crab about 100 mm long (organics, M26). Concept #1226, arc #1438, docs/asset_process.md section 11.

Brief: a pale spiral snail shell on its back, a rust-red body, two claws (+X larger), four walking legs and eyes on
stalks poking out of the shell opening. Smooth-shaded.

Frame: Y up, front toward +Z, the legs' tips on Y=0, the bounds centred on X and Z. The shell is one ruled loft along a
logarithmic turbospiral (its apex up and back, its opening forward and down, where the body comes out); everything else
is small ruled lofts that run into the body. Roles, all existing: creature_bone (shell), creature_shell (body, claws,
legs, stalks), octopus_eye (eyes). No new swatch. Rigid: no skeleton, script or behaviour.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "hermit_crab", "organics"
USES: list[str] = []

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


def claw(s: float, side: float) -> list[tuple[bd.Shape, str]]:
    """A claw on +X scaled by s about its shoulder, mirrored for side=-1: two arm segments, a palm and two fingers."""
    sh = v(6.5, 17.0, 17.0)

    def P(x, y, z):
        q = sh + s * v(x, y, z)
        return v(side * q[0], q[1], q[2])

    elbow, wrist = P(9, -2, 8), P(11, -3, 17)
    p0, p1 = P(11, -3, 15), P(7, -2, 31)
    ax = p1 - p0
    palm = bd.Solid.make_loft(
        [ring(p0 + ax * t, ax, 1.0, 10, sx=7.0 * s * f, sy=5.2 * s * f) for t, f in [(0.0, 0.55), (0.3, 1.0), (0.75, 1.0), (1.0, 0.75)]], ruled=True)
    fixed = seg(P(8, -4.2, 29), P(4.5, -4.5, 45), 3.6 * s, 0.8 * s)
    moving = seg(P(8, 1.6, 29), P(3.5, -0.5, 44), 3.4 * s, 0.7 * s)
    arm = [seg(sh, elbow, 3.8 * s, 3.4 * s), seg(elbow, wrist, 3.4 * s, 3.1 * s)]
    return [(x, BODY) for x in arm + [palm, fixed, moving]]


def leg(side: float, z0: float, dz: float) -> list[tuple[bd.Shape, str]]:
    pts = [v(side * 7.0, 17.0, z0), v(side * 20.0, 26.0, z0 + dz * 0.4), v(side * 33.0, 12.0, z0 + dz * 0.8), v(side * 38.0, 0.0, z0 + dz)]
    rs = [4.4, 3.8, 3.0, 1.1]
    return [(seg(pts[i], pts[i + 1], rs[i], rs[i + 1], 7), BODY) for i in range(3)]


def parts() -> list[tuple[bd.Shape, str]]:
    out: list[tuple[bd.Shape, str]] = [(shell(), SHELL)]
    out.append((ellipsoid((0, 18, 9), 11.0, 9.5, 14.0), BODY))
    out.append((ellipsoid((0, 23, 3), 13.0, 12.0, 12.0), BODY))      # the part going into the opening
    out += claw(1.0, 1.0) + claw(0.68, -1.0)
    for side in (1.0, -1.0):
        out += leg(side, 14.0, 12.0) + leg(side, 5.0, -2.0)
        out.append((seg((side * 4.0, 25.0, 15.0), (side * 5.0, 34.0, 20.0), 1.5, 1.3, 6), BODY))
        out.append((ellipsoid((side * 5.0, 35.2, 20.5), 2.5, 2.8, 2.5, 8), EYE))
    return out


def solids() -> list[Solid]:
    ps = parts()
    lo = [min(bbox_mm(s)[0][i] for s, _ in ps) for i in range(3)]
    hi = [max(bbox_mm(s)[1][i] for s, _ in ps) for i in range(3)]
    k = LENGTH / (hi[2] - lo[2])
    ps = [(s.scale(k), r) for s, r in ps]
    lo = [min(bbox_mm(s)[0][i] for s, _ in ps) for i in range(3)]
    hi = [max(bbox_mm(s)[1][i] for s, _ in ps) for i in range(3)]
    mv = bd.Location((-(lo[0] + hi[0]) / 2, -lo[1], -(lo[2] + hi[2]) / 2))
    return [Solid(s.moved(mv), r, shading="smooth", crease_deg=CREASE) for s, r in ps]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sol = solids()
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
    rep = export_solids_glb(sol, d / f"{SLUG}.glb", "HermitCrab")
    tris = rep["triangles"]
    expect(tris <= BUDGET, f"{tris} triangles; the budget is {BUDGET}")
    s = Scene("HermitCrab")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d, hi)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Hermit crab, 10 cm: a pale spiral snail shell on its back, a rust-red body, two claws (+X larger), four "
                   "walking legs and eyes on stalks at the shell opening. Static, smooth-shaded; no script.",
        "tags": ["organic", "crab", "hermit_crab", "creature", "rigid", "shell"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0], 1), round(hi[2] - lo[2], 1)],
        "stand_out_mm": round(hi[1], 1),
        "mount": "legs on Y=0, centred on X/Z at the origin, front (claws) toward +Z; no behaviour",
        "triangles": tris,
    })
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
