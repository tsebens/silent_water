"""moon_jelly: a static moon jelly (organics), about 30 cm across, centred on the origin, Y up, front toward +Z.

Concept (#1218): a shallow translucent saucer bell with four pale horseshoe rings (the gonads) seen through the top, a
fringe of very short fine tentacles on the rim and four short frilly oral arms hanging from the centre. Smooth-shaded
where organic (bell, arms), crisp where edged (the bell's lip keeps a hard edge from the 40 degree crease).

Roles are existing ones (no new swatch): the bell and fringe `anemone_column` (pale teal), the rings and arms
`creature_bone` (the palest warm swatch there is). Modelled Z-up (the bell's axis is Z) and turned into Y-up at the end.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb, prism
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count
from cadkit.solids import surfaces

SLUG, GROUP = "moon_jelly", "organics"
USES: list[str] = []

BELL_R, BELL_H = 150.0, 80.0                 # bell radius and height (mm): 30 cm across
OUTER = [(0.0, 72.0), (40.0, 70.0), (80.0, 63.0), (115.0, 50.0), (138.0, 32.0), (148.0, 14.0), (150.0, 5.0)]   # (radius, z), centre to rim
INNER = [(143.0, 0.5), (110.0, 8.0), (60.0, 20.0), (25.0, 28.0), (0.0, 31.0)]                  # the underside, rim to centre
RING_RADIUS, RING_MAJOR, RING_MINOR, RING_SINK = 52.0, 20.0, 5.0, 3.5     # horseshoe rings, 4 around the crown
RING_GAP_DEG = 100.0                         # the opening of each horseshoe, toward the centre
FRINGE_COUNT, FRINGE_R, FRINGE_LEN, FRINGE_W = 80, 1.0, 14.0, 148.0
ARMS, ARM_LEN, ARM_W0, ARM_W1, ARM_T, ARM_OUT = 4, 140.0, 16.0, 8.0, 5.0, 16.0    # oral arms: length, widths, thickness, splay deg
ARM_SECTIONS, ARM_FRILL = 16, 0.3
MAX_TRIANGLES = 8000
SECTORS, ARM_BONES = 8, 3                    # rim bones around the bell; bones per oral arm
RIM_HEAD_R, CROWN_Z = 100.0, 60.0            # radius where each rim bone starts (mm); the crown bone's head height
MAX_BIND = 170.0                             # far-binding limit (mm): the crown bone blends into the bell out to the rim bones
SMOOTH_TOL, SMOOTH_ANG = 1.0, 0.5


def _bell() -> bd.Shape:
    with bd.BuildPart() as b:
        with bd.BuildSketch(bd.Plane.XZ):
            with bd.BuildLine():
                bd.Spline(*OUTER, tangents=[(1, 0), (0.15, -1)])
                bd.Line(OUTER[-1], INNER[0])
                bd.Spline(*INNER, tangents=[(-1, 0.1), (-1, 0)])
                bd.Line(INNER[-1], OUTER[0])
            bd.make_face()
        bd.revolve(axis=bd.Axis.Z)
    return b.part


def _surface_z(r: float) -> float:
    """Height of the bell's top at radius r (linear between the outline points)."""
    for (r0, z0), (r1, z1) in zip(OUTER, OUTER[1:]):
        if r0 <= r <= r1:
            return z0 + (z1 - z0) * (r - r0) / (r1 - r0)
    return OUTER[-1][1]


def _ring(angle_deg: float) -> bd.Shape:
    """One horseshoe lying on the bell's top at `angle_deg`, open toward the centre, its tube sunk into the surface."""
    t = bd.Solid.make_torus(RING_MAJOR, RING_MINOR)
    gap = bd.Box(RING_MAJOR * 2, RING_MAJOR * 2 * math.tan(math.radians(RING_GAP_DEG / 2)), RING_MINOR * 4,
                 align=(bd.Align.MAX, bd.Align.CENTER, bd.Align.CENTER))   # wedge approximated by a slab on -X
    t = t - gap.moved(bd.Location((RING_MAJOR * 0.35, 0, 0)))
    z = _surface_z(RING_RADIUS) + RING_MINOR - RING_SINK
    a = math.radians(angle_deg)
    return t.moved(bd.Location((RING_RADIUS * math.cos(a), RING_RADIUS * math.sin(a), z))).rotate(
        bd.Axis((RING_RADIUS * math.cos(a), RING_RADIUS * math.sin(a), 0), (0, 0, 1)), angle_deg)


def _arm(k: int) -> bd.Shape:
    """A frilly ribbon hanging from the bell's underside: wide at the root, narrowing, with a wavy edge."""
    secs = []
    for i in range(ARM_SECTIONS):
        f = i / (ARM_SECTIONS - 1)
        w = (ARM_W0 + (ARM_W1 - ARM_W0) * f) * (1.0 + ARM_FRILL * math.sin(f * 7.0 * math.pi) * (0.4 + f))
        z = 3.0 - ARM_LEN * f
        pts = [bd.Vector(w * math.cos(2 * math.pi * j / 12), ARM_T * 0.5 * math.sin(2 * math.pi * j / 12) * (1.0 - 0.4 * f), z)
               for j in range(12)]
        secs.append(bd.Wire.make_polygon(pts, close=True))
    arm = bd.Solid.make_loft(secs, ruled=False)
    arm = arm.rotate(bd.Axis.Y, ARM_OUT)                  # splay outward toward +X
    arm = arm.moved(bd.Location((22.0, 0, INNER[-1][1] - 1.0)))
    return arm.rotate(bd.Axis.Z, 360.0 / ARMS * k)


def _fringe() -> list[bd.Shape]:
    out = []
    for i in range(FRINGE_COUNT):
        a = 2 * math.pi * i / FRINGE_COUNT
        out.append(at(prism(3, FRINGE_R, FRINGE_LEN), FRINGE_W * math.cos(a), FRINGE_W * math.sin(a), FRINGE_LEN + 1.0, rx=180))
    return out


def _wedge(k: int) -> bd.Shape:
    """The sector of the bell around the rim bone `k` (45 degrees wide), as a prism to cut the bell with."""
    half = math.pi / SECTORS
    a = 2 * math.pi * k / SECTORS
    pts = [(0.0, 0.0)] + [(400.0 * math.cos(a + t), 400.0 * math.sin(a + t)) for t in (-half, 0.0, half)]
    return bd.extrude(bd.Face(bd.Wire.make_polygon([bd.Vector(x, y, -200.0) for x, y in pts], close=True)), 400.0)


def _sector(angle_rad: float) -> int:
    return int(((math.degrees(angle_rad) + 360.0 / SECTORS / 2 + 0.01) % 360.0) // (360.0 / SECTORS))


def _arm_line(k: int) -> list[tuple[float, float, float]]:
    """The centreline of oral arm k in the Z-up modelling frame (mm), root to tip."""
    ao, kz = math.radians(ARM_OUT), math.radians(360.0 / ARMS * k)
    out = []
    for f in (0.0, 1.0):
        z = 3.0 - ARM_LEN * f
        x, zz = z * math.sin(ao) + 22.0, z * math.cos(ao) + INNER[-1][1] - 1.0
        out.append((x * math.cos(kz), x * math.sin(kz), zz))
    return out


def up(shape: bd.Shape) -> bd.Shape:
    """Z-up modelling frame to Y-up."""
    return shape.rotate(axis=bd.Axis.X, angle=-90)


def solids() -> tuple[list[Solid], list[Solid], Skeleton]:
    """The jelly bound to its skeleton, the same parts unbound, and the skeleton."""
    bell = _bell()
    rings = [_ring(45.0 + 90.0 * k) for k in range(4)]
    arms = [_arm(k) for k in range(ARMS)]
    fringe = _fringe()
    allshapes = [bell] + rings + arms + fringe
    boxes = [bbox_mm(s) for s in allshapes]
    lo = [min(b[0][c] for b in boxes) for c in range(3)]
    hi = [max(b[1][c] for b in boxes) for c in range(3)]
    w, d = hi[0] - lo[0], hi[1] - lo[1]
    blo, bhi = bbox_mm(bell)
    diam = bhi[0] - blo[0]
    expect(285.0 <= diam <= 315.0, f"bell {diam:.0f} mm across; the concept says about 300")
    expect(285.0 <= w <= 315.0 and 285.0 <= d <= 315.0, f"jelly {w:.0f} x {d:.0f} mm across; about 300")
    expect(len(bell.solids()) == 1, "the bell is one solid")
    expect(60.0 <= bhi[2] - blo[2] <= 100.0, f"bell {bhi[2] - blo[2]:.0f} mm tall; a shallow saucer, about 80")
    for r in rings:
        expect(bbox_mm(r)[1][2] > _surface_z(RING_RADIUS), "each horseshoe ring shows above the bell's top")
    expect(hi[2] - bhi[2] < 5.0, "nothing stands above the bell")
    # centre the whole animal
    shift = bd.Location((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -(lo[2] + hi[2]) / 2))
    sx, sy, sz = shift.position.X, shift.position.Y, shift.position.Z

    def frame(p: tuple[float, float, float]) -> tuple[float, float, float]:
        """A point in the Z-up modelling frame, in the final centred Y-up frame."""
        x, y, z = p[0] + sx, p[1] + sy, p[2] + sz
        return (x, z, -y)

    bones = [Bone("root", frame((0.0, 0.0, CROWN_Z)), frame((0.0, 0.0, CROWN_Z - 20.0)))]
    for k in range(SECTORS):
        a = 2 * math.pi * k / SECTORS
        rz = (_surface_z(RIM_HEAD_R) + INNER[1][1]) / 2
        bones.append(Bone(f"rim_{k}", frame((RIM_HEAD_R * math.cos(a), RIM_HEAD_R * math.sin(a), rz)),
                          frame((BELL_R * math.cos(a), BELL_R * math.sin(a), 8.0)), "root"))
    for k in range(ARMS):
        pts = _arm_line(k)
        bones += lay_chain(f"arm{k}_", [frame(p) for p in pts], ARM_BONES, "root")
    skel = Skeleton(bones)

    def bind(sector_k: int):
        return Chain(["root", f"rim_{sector_k}"])

    def parts(bound: bool) -> list[Solid]:
        def mk(shape, role, binding, **kw):
            return Solid(up(shape.moved(shift)), role, binding if bound else None, **kw)
        out = []
        for k in range(SECTORS):
            piece = bell & _wedge(k)
            out.append(mk(piece, "anemone_column", bind(k), shading="smooth"))
        out += [mk(r, "creature_bone", Rigid("root"), shading="smooth") for r in rings]
        out += [mk(a, "creature_bone", Chain([f"arm{k}_{i}" for i in range(ARM_BONES)]), shading="smooth")
                for k, a in enumerate(arms)]
        out += [mk(f, "anemone_column", Rigid(f"rim_{_sector(2 * math.pi * i / FRINGE_COUNT)}")) for i, f in enumerate(fringe)]
        return out
    return parts(True), parts(False), skel


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts, static, skel = solids()
    expect_bone_count(skel, SLUG)
    expect(len(skel.bones) == 1 + SECTORS + ARMS * ARM_BONES, f"{len(skel.bones)} bones is not a crown, {SECTORS} rim bones and {ARM_BONES} per arm")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "MoonJelly", smooth_tol_mm=SMOOTH_TOL, smooth_ang=SMOOTH_ANG, skeleton=skel)
    static_pos = np.concatenate([sf[1] for sf in surfaces(static, smooth_tol_mm=SMOOTH_TOL, smooth_ang=SMOOTH_ANG)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND, static_mm=static_pos)
    tris = rep["triangles"]
    lo, hi = rep["bbox_m"]
    expect(0.285 <= hi[0] - lo[0] <= 0.315 and 0.285 <= hi[2] - lo[2] <= 0.315, f"exported {hi[0] - lo[0]:.3f} x {hi[2] - lo[2]:.3f} m; bell about 0.30 m across")
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the arc allows {MAX_TRIANGLES}")
    s = Scene("MoonJelly")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Moon jelly, 30 cm across: a shallow pale saucer bell with four horseshoe rings on top, a fringe of very short "
                   "fine tentacles on the rim and four short frilly oral arms. Smooth-shaded, static, no script.",
        "tags": ["organic", "jelly", "moon jelly", "jellyfish", "creature"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [300.0, 300.0],
        "stand_out_mm": round((hi[1] - lo[1]) * 1000.0, 1),
        "mount": "centred on the origin, Y up, front toward +Z; rigged, no behaviour",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    c = [0.0, 0.0, 0.0]
    cams = [
        {"name": "concept_primary", "pos": [0.0, 0.3, 0.55], "look_at": c, "fov": 40.0},
        {"name": "concept_side", "pos": [0.0, 0.0, 1.0], "look_at": c, "ortho": 0.4},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
