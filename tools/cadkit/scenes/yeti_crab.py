"""yeti_crab: a static yeti crab about 150 mm long (organics, M27). Concept #1255, arc #1517, docs/asset_process.md section 11.

Brief: a smooth white eyeless carapace, a curled abdomen ending in a tail fan, three walking legs a side and two long arms
ending in claws, the arms covered in dense pale bristles (short tapered spines). Smooth-shaded where organic, crisp (flat)
where it has edges: the bristles.

Frame: Y up, front (the claws) toward +Z, the legs' tips on Y=0, the bounds centred on X and Z. Everything is a small ruled
loft that runs into its neighbour (nothing is boolean-unioned). Roles, all existing, no new swatch: fish_white (carapace,
abdomen, legs), creature_bone (arms, claws, bristles). Static: no rig, no script.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "yeti_crab", "organics"
USES: list[str] = []
LENGTH = 150.0                 # overall Z extent, mm (claw tips to tail fan)
TOL = 0.10
BUDGET = 8000
SHELL, BRISTLE = "fish_white", "creature_bone"
CREASE = 50.0

LEG_SLOTS = [(14.0, 12.0), (2.0, 2.0), (-10.0, -12.0)]      # (root z, Z travel of the leg), front to back
LEG_R = [2.6, 2.2, 1.8, 0.4]
# arm on +X: shoulder, elbow, wrist, palm end (x, y, z) and the radius at each
ARM = [((13.0, 25.0, 22.0), 7.5), ((30.0, 27.0, 46.0), 10.5), ((36.0, 19.0, 74.0), 12.0), ((36.0, 15.0, 98.0), 11.0)]
FINGERS = [((36.0, 10.0, 96.0), (32.0, 5.0, 114.0)), ((36.0, 21.0, 96.0), (31.0, 17.0, 112.0))]    # fixed, moving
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


def leg_solids(z0: float, dz: float) -> list[bd.Shape]:
    p = [v(14.0, 25.0, z0), v(32.0, 38.0, z0 + dz * 0.35), v(46.0, 22.0, z0 + dz * 0.75), v(52.0, 0.0, z0 + dz)]
    return [seg(p[i], p[i + 1], LEG_R[i], LEG_R[i + 1], 6) for i in range(3)]


def arm_solids() -> tuple[list[bd.Shape], list[bd.Shape]]:
    """(arm segments and fingers, bristles) of the +X arm."""
    segs: list[bd.Shape] = []
    spines: list[bd.Shape] = []
    for i in range(len(ARM) - 1):
        (p0, r0), (p1, r1) = ARM[i], ARM[i + 1]
        segs.append(seg(p0, p1, r0, r1, 10))
        p0, p1 = v(*p0), v(*p1)
        t = unit(p1 - p0)
        a, b = basis(t)
        n = SPINE_RINGS[i]
        for j in range(n):
            f = (j + 0.6) / n
            r = r0 + (r1 - r0) * f
            c = p0 + (p1 - p0) * f
            for k in range(SPINE_AROUND):
                th = 2 * math.pi * (k + 0.5 * (j % 2)) / SPINE_AROUND
                out = math.cos(th) * a + math.sin(th) * b
                base = c + out * (r - 0.6)
                d = unit(out * 0.75 + t * 0.7)                    # swept toward the claw
                spines.append(seg(base, base + d * SPINE_LEN, SPINE_R, 0.15, 3))
    for a, b in FINGERS:
        segs.append(seg(a, b, FINGER_R0, FINGER_R1, 8))
    # a ring of bristles round the palm's end, where the fingers start
    return segs, spines


def parts() -> list[tuple[bd.Shape, str, str]]:
    """(shape, role, shading)."""
    out: list[tuple[bd.Shape, str, str]] = []
    out.append((ellipsoid((0, 27, 0), 20.0, 12.5, 29.0, 16), SHELL, "smooth"))             # carapace
    out.append((ellipsoid((0, 21, 2), 17.0, 7.0, 25.0, 14), SHELL, "smooth"))              # underside
    out.append((seg((0, 27, 20), (0, 26, 36), 9.0, 1.6, 8), SHELL, "smooth"))             # rostrum, eyeless
    ab, fan = abdomen()
    out += [(s, SHELL, "smooth") for s in ab]
    for z0, dz in LEG_SLOTS:
        for s in leg_solids(z0, dz):
            out += [(s, SHELL, "smooth"), (mirror(s), SHELL, "smooth")]
    segs, spines = arm_solids()
    out += [(s, BRISTLE, "smooth") for s in segs] + [(mirror(s), BRISTLE, "smooth") for s in segs]
    out += [(bd.Compound(spines), BRISTLE, "flat"), (mirror(bd.Compound(spines)), BRISTLE, "flat")]
    return out


def solids() -> list[Solid]:
    ps = parts()
    lo = [min(bbox_mm(s)[0][i] for s, _, _ in ps) for i in range(3)]
    hi = [max(bbox_mm(s)[1][i] for s, _, _ in ps) for i in range(3)]
    k = LENGTH / (hi[2] - lo[2])
    ps = [(s.scale(k), r, sh) for s, r, sh in ps]
    lo = [min(bbox_mm(s)[0][i] for s, _, _ in ps) for i in range(3)]
    hi = [max(bbox_mm(s)[1][i] for s, _, _ in ps) for i in range(3)]
    mv = bd.Location((-(lo[0] + hi[0]) / 2, -lo[1], -(lo[2] + hi[2]) / 2))
    return [Solid(s.moved(mv), r, shading=sh, crease_deg=CREASE) if sh == "smooth" else Solid(s.moved(mv), r) for s, r, sh in ps]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sol = solids()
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
    rep = export_solids_glb(sol, d / f"{SLUG}.glb", "YetiCrab")
    tris = rep["triangles"]
    expect(tris <= BUDGET, f"{tris} triangles; the budget is {BUDGET}")
    s = Scene("YetiCrab")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Yeti crab, 15 cm long: a smooth white eyeless carapace, a curled abdomen with a tail fan, three walking legs "
                   "a side, and two long bristled arms (short tapered spines) ending in claws, toward +Z. Static, smooth-shaded "
                   "where organic. No rig, no script.",
        "tags": ["organic", "crab", "yeti_crab", "creature", "bristles", "claws"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0], 1), round(hi[2] - lo[2], 1)],
        "stand_out_mm": round(hi[1], 1),
        "mount": "legs on Y=0, centred on X/Z at the origin, front (claws) toward +Z; no behaviour",
        "triangles": tris,
    })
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
