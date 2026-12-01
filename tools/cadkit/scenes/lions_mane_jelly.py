"""Lion's mane jelly (organics): an eight-lobed scalloped bell about 1 m across, a ruffled frill of oral arms beneath
and a trailing mass of fine tentacles, about 5 m from crown to the longest tip.

Concept #1239: assets/models/organics/lions_mane_jelly/concept/. Rigged (cadkit skeleton, no script or behaviour). Frame
(organics, asset_process.md section 1): Y up, centred on the origin, front toward +Z.

Everything is built from triangles, to hold the budget: the bell is a lathe whose radius swells at eight lobes (more
toward the rim); the frill is two staggered rippled skirts, each a thin double-sided sheet; the tentacles are
three-sided tapering tubes that curve and drift inward as they fall. No new swatch: the bell is `fish_orange`
(red-orange) and the frill and tentacles are `organic_ochre` (amber).

Skeleton (bones in the centred Y-up frame): `root` at the crown; `rim_0`..`rim_7`, one per lobe, each under `root`,
bind that lobe's sector of the bell (so a rim bone swings its lobe, or all eight scale the bell for a pulse);
`frill0_0`..`frill3_2`, a three-bone chain per quadrant of the two skirts; `tent0_0`..`tent7_4`, a five-bone chain
per eighth of the tentacle mass (eleven fine tentacles share each chain). All chains hang from `root`.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Chain, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count
from cadkit.solids import surfaces

SLUG, GROUP = "lions_mane_jelly", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
BELL_ROLE, FRILL_ROLE = "lions_mane_bell", "lions_mane_frill"

BELL_R, BELL_H = 440.0, 330.0           # bell radius at the lobes' tips and height (mm): just under 1 m across
LOBES, LOBE_AMP = 8, 0.17               # lobe count; swell at the rim as a fraction of radius
BELL_RINGS, BELL_SEGS = 12, 64          # profile rings, segments around (8 per lobe)
BELL_SWEEP_DEG = 100.0                  # profile angle from crown to rim (past 90: the rim tucks in a little)
SKIRTS = [  # (top y, depth, top radius, bottom radius, ripples, ripple amplitude fraction, phase) mm
    (-20.0, 330.0, 150.0, 300.0, 22, 0.16, 0.0),
    (-70.0, 360.0, 110.0, 230.0, 17, 0.20, 1.1),
]
SKIRT_RINGS, SKIRT_SEGS = 5, 66
TENTACLES, TENT_SEGS, TENT_SIDES = 88, 6, 3
TENT_R0, TENT_R1 = 11.0, 2.0             # radius at the root and near the tip (mm)
TENT_MIN, TENT_MAX = 2600.0, 4650.0     # length (mm) of the shortest and longest tentacle
RIM_BONES, FRILL_QUADS, FRILL_BONES, TENT_GROUPS, TENT_BONES = 8, 4, 3, 8, 5
MAX_BIND = 1000.0                       # far-binding limit (mm): a tentacle chain bone is about 0.9 m long, and blends into its neighbour
TOTAL_MM = 5000.0                       # crown to the longest tentacle tip


def _tri(a, b, c) -> bd.Face:
    return bd.Face(bd.Wire.make_polygon([bd.Vector(*a), bd.Vector(*b), bd.Vector(*c)], close=True))


def _grid(p, rings: int, segs: int, flip: bool = False) -> list[bd.Face]:
    """Triangles over a (rings+1) x segs grid of points p(i, j), j wrapping; i=0 may be a single point."""
    out = []
    for i in range(rings):
        for j in range(segs):
            a, b, c, d = p(i, j), p(i, j + 1), p(i + 1, j + 1), p(i + 1, j)
            quads = [(a, d, c), (a, c, b)] if not flip else [(a, c, d), (a, b, c)]
            for t in quads:
                if len({tuple(round(x, 4) for x in q) for q in t}) == 3:   # drop the degenerate triangles at a pole
                    out.append(_tri(*t))
    return out


def _bell_profile(t: float) -> tuple[float, float]:
    """(radius, y) of the bell outline at t in 0..1 from the crown, before the lobes."""
    ang = math.radians(BELL_SWEEP_DEG) * t
    return BELL_R * math.sin(ang), BELL_H * math.cos(ang)


def bell() -> list[bd.Face]:
    """The scalloped dome (outside faces) and its shallow underside."""
    def p(i: int, j: int) -> tuple[float, float, float]:
        t = i / BELL_RINGS
        r, y = _bell_profile(t)
        th = 2 * math.pi * j / BELL_SEGS
        r *= 1.0 + LOBE_AMP * t ** 1.5 * math.cos(LOBES * th)           # a swell at each lobe, growing toward the rim
        y -= 55.0 * t ** 1.5 * (1.0 - math.cos(LOBES * th)) * 0.5       # the rim rises into each lobe's groove
        return (r * math.cos(th), y, r * math.sin(th))

    def u(i: int, j: int) -> tuple[float, float, float]:   # underside: from the rim in to a point under the centre
        k = i / 3
        x, y, z = p(BELL_RINGS, j)
        return (x * (1.0 - k), y + 110.0 * k, z * (1.0 - k))
    return _grid(p, BELL_RINGS, BELL_SEGS, flip=True) + _grid(u, 3, BELL_SEGS, flip=True)


def skirt(spec) -> list[bd.Face]:
    """A rippled hanging sheet, both sides so it reads from any angle."""
    top_y, depth, r0, r1, ripples, amp, phase = spec

    def p(i: int, j: int) -> tuple[float, float, float]:
        f = i / SKIRT_RINGS
        th = 2 * math.pi * j / SKIRT_SEGS
        r = (r0 + (r1 - r0) * f) * (1.0 + amp * f * math.sin(ripples * th + phase))
        y = top_y - depth * f + 28.0 * f * math.sin(ripples * th + phase + 1.3)
        return (r * math.cos(th), y, r * math.sin(th))
    return _grid(p, SKIRT_RINGS, SKIRT_SEGS) + _grid(p, SKIRT_RINGS, SKIRT_SEGS, flip=True)


def _tent_pts(k: int) -> list[tuple[float, float, float]]:
    """The centreline of tentacle k (root to tip): it hangs from under the bell, drifting inward and swaying."""
    golden = math.pi * (3.0 - math.sqrt(5.0))
    f = (k + 0.5) / TENTACLES
    a0 = golden * k
    root_r = 60.0 + 340.0 * math.sqrt(f)               # roots spread over the underside
    length = TENT_MIN + (TENT_MAX - TENT_MIN) * ((k * 37) % TENTACLES) / (TENTACLES - 1)
    root_y = 40.0 - 0.18 * root_r                       # under the bell's cavity (the bell is hollow beneath)
    pts = []
    for i in range(TENT_SEGS + 1):
        s = i / TENT_SEGS
        r = root_r * (1.0 - 0.55 * s)
        a = a0 + 0.35 * s
        sway = 55.0 * s * math.sin(5.0 * s + k)
        x = (r + sway) * math.cos(a)
        z = (r + sway) * math.sin(a)
        pts.append((x, root_y - length * s, z))
    return pts


def _tent_group(k: int) -> int:
    return _sector(math.pi * (3.0 - math.sqrt(5.0)) * k, TENT_GROUPS)


def _sector(angle_rad: float, n: int) -> int:
    """Which of n equal sectors, centred on angles 2*pi*i/n (X toward Z), an angle in the XZ plane falls in."""
    return int(((math.degrees(angle_rad) + 180.0 / n + 360.0) % 360.0) // (360.0 / n))


def _face_sector(f: bd.Face, n: int) -> int:
    c = f.center()
    return _sector(math.atan2(c.Z, c.X), n)


def tentacle(k: int) -> list[bd.Face]:
    """A tapering three-sided tube along `_tent_pts(k)`, k in 0..TENTACLES-1."""
    pts = _tent_pts(k)
    faces: list[bd.Face] = []
    rings = []
    for i, c in enumerate(pts):
        s = i / TENT_SEGS
        nxt = pts[min(i + 1, TENT_SEGS)]
        prv = pts[max(i - 1, 0)]
        tv = bd.Vector(nxt[0] - prv[0], nxt[1] - prv[1], nxt[2] - prv[2]).normalized()
        pl = bd.Plane(origin=c, z_dir=tv)
        rad = TENT_R0 + (TENT_R1 - TENT_R0) * min(s * 1.2, 1.0)
        ring = []
        for m in range(TENT_SIDES):
            q = pl.from_local_coords(bd.Vector(rad * math.cos(2 * math.pi * m / TENT_SIDES),
                                                rad * math.sin(2 * math.pi * m / TENT_SIDES), 0.0))
            ring.append((q.X, q.Y, q.Z))
        rings.append(ring)
    for i in range(TENT_SEGS - 1):
        for m in range(TENT_SIDES):
            a, b = rings[i][m], rings[i][(m + 1) % TENT_SIDES]
            c, d = rings[i + 1][(m + 1) % TENT_SIDES], rings[i + 1][m]
            faces += [_tri(a, d, c), _tri(a, c, b)]
    tip = (pts[-1][0], pts[-1][1] - 30.0, pts[-1][2])
    for m in range(TENT_SIDES):
        faces.append(_tri(rings[-1][m], tip, rings[-1][(m + 1) % TENT_SIDES]))
    # close the last band to the tip ring
    for m in range(TENT_SIDES):
        a, b = rings[-2][m], rings[-2][(m + 1) % TENT_SIDES]
        c, d = rings[-1][(m + 1) % TENT_SIDES], rings[-1][m]
        faces += [_tri(a, d, c), _tri(a, c, b)]
    return faces


def _axis_tent(g: int) -> list[tuple[float, float, float]]:
    """The mean centreline of the tentacles in group g, stretched to the longest length."""
    ms = [_tent_pts(k) for k in range(TENTACLES) if _tent_group(k) == g]
    y0 = sum(m[0][1] for m in ms) / len(ms)
    return [(sum(m[i][0] for m in ms) / len(ms), y0 - TENT_MAX * i / TENT_SEGS, sum(m[i][2] for m in ms) / len(ms))
            for i in range(TENT_SEGS + 1)]


def _axis_frill(q: int) -> list[tuple[float, float, float]]:
    a = 2 * math.pi * q / FRILL_QUADS
    top = sum(sp[0] for sp in SKIRTS) / len(SKIRTS)
    depth = sum(sp[1] for sp in SKIRTS) / len(SKIRTS)
    r0 = sum(sp[2] for sp in SKIRTS) / len(SKIRTS)
    r1 = sum(sp[3] for sp in SKIRTS) / len(SKIRTS)
    return [(r0 * math.cos(a), top, r0 * math.sin(a)), (r1 * math.cos(a), top - depth, r1 * math.sin(a))]


def solids() -> tuple[list[Solid], list[Solid], Skeleton]:
    """The jelly bound to its skeleton, the same parts unbound, and the skeleton."""
    bell_faces = bell()
    frill_faces = [f for sp in SKIRTS for f in skirt(sp)]
    tents = [tentacle(k) for k in range(TENTACLES)]
    allshape = bd.Compound(bell_faces + frill_faces + [f for t in tents for f in t])
    lo, hi = bbox_mm(allshape)
    shift = bd.Location((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -(lo[2] + hi[2]) / 2))
    sx, sy, sz = shift.position.X, shift.position.Y, shift.position.Z

    def fr(p: tuple[float, float, float]) -> tuple[float, float, float]:
        return (p[0] + sx, p[1] + sy, p[2] + sz)

    rim_r = _bell_profile(1.0)[0]
    bones = [Bone("root", fr((0.0, BELL_H * 0.9, 0.0)), fr((0.0, BELL_H * 0.5, 0.0)))]
    for k in range(RIM_BONES):
        a = 2 * math.pi * k / RIM_BONES
        bones.append(Bone(f"rim_{k}", fr((0.45 * rim_r * math.cos(a), BELL_H * 0.55, 0.45 * rim_r * math.sin(a))),
                          fr((rim_r * math.cos(a), _bell_profile(1.0)[1] * 0.8, rim_r * math.sin(a))), "root"))
    for q in range(FRILL_QUADS):
        bones += lay_chain(f"frill{q}_", [fr(p) for p in _axis_frill(q)], FRILL_BONES, "root")
    for g in range(TENT_GROUPS):
        bones += lay_chain(f"tent{g}_", [fr(p) for p in _axis_tent(g)], TENT_BONES, "root")
    skel = Skeleton(bones)

    def parts(bound: bool) -> list[Solid]:
        def mk(faces, role, binding):
            return Solid(bd.Compound(faces).moved(shift), role, binding if bound else None, shading="smooth")
        out = [mk([f for f in bell_faces if _face_sector(f, RIM_BONES) == k], BELL_ROLE, Chain(["root", f"rim_{k}"]))
               for k in range(RIM_BONES)]
        out += [mk([f for f in frill_faces if _face_sector(f, FRILL_QUADS) == q], FRILL_ROLE,
                   Chain([f"frill{q}_{i}" for i in range(FRILL_BONES)])) for q in range(FRILL_QUADS)]
        out += [mk([f for k in range(TENTACLES) if _tent_group(k) == g for f in tents[k]], FRILL_ROLE,
                   Chain([f"tent{g}_{i}" for i in range(TENT_BONES)])) for g in range(TENT_GROUPS)]
        return out
    return parts(True), parts(False), skel


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts, static, skel = solids()
    expect_bone_count(skel, SLUG)
    want = 1 + RIM_BONES + FRILL_QUADS * FRILL_BONES + TENT_GROUPS * TENT_BONES
    expect(len(skel.bones) == want, f"{len(skel.bones)} bones is not the {want} planned")
    sb = [bbox_mm(bd.Compound([s.shape for s in parts if s.role == BELL_ROLE]))]
    blo, bhi = sb[0]
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    bell_w = max(bhi[0] - blo[0], bhi[2] - blo[2])
    expect(900.0 <= bell_w <= 1100.0, f"bell {bell_w:.0f} mm across; the concept says about 1 m")
    height = hi[1] - lo[1]
    expect(4500.0 <= height <= 5300.0, f"{height:.0f} mm from crown to the longest tentacle; about 5 m")
    expect(bhi[1] - blo[1] < 450.0, f"bell {bhi[1] - blo[1]:.0f} mm tall; a dome, not a column")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "LionsManeJelly", skeleton=skel)
    static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND, static_mm=static_pos)
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("LionsManeJelly")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d, height)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Lion's mane jelly, 1 m across the bell and about 5 m long: a red-orange eight-lobed scalloped bell, a "
                   "ruffled amber frill of oral arms and a trailing mass of fine tentacles. Rigged (root, a rim bone per lobe, "
                   "frill and tentacle chains), centred on the origin, no script.",
        "tags": ["organic", "jelly", "lion's mane", "jellyfish", "creature"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(height),
        "mount": "centred on the origin, Y up, front toward +Z; rigged, no behaviour",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d, height: float) -> None:
    """Review cameras: the concept's two views (three-quarter, side), the whole animal in frame."""
    top = height / 2000.0   # half the height in metres, to aim at the bell
    cams = [
        {"name": "concept_primary", "pos": [0.0, top + 0.9, 2.6], "look_at": [0.0, top - 0.4, 0.0], "fov": 45.0},
        {"name": "concept_side", "pos": [6.0, 0.0, 0.0], "look_at": [0.0, 0.0, 0.0], "ortho": 5.4},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
