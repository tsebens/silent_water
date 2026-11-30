"""Giant isopod (organics): a pale lilac-grey, armoured, woodlouse-like crustacean about 30 cm long.

Concept #1252: assets/models/organics/giant_isopod/concept/. Rigged (M27.46): no script or behaviour. Frame (organics,
asset_process.md section 1): Y up, feet on Y=0, centred on X/Z, front (the head and antennae) toward +Z.

The back is one lofted surface of overlapping dorsal plates: a head shield, seven plates (one per leg pair) and three
narrow tail plates. Each plate starts a little smaller than the one in front and swells to full size at its rear edge, so
every plate overhangs the next; the step between two plates is a near-vertical strip, which smooth shading keeps as a
crisp fold (crease angle). Below are a flat belly, seven jointed legs per side, two antennae, two large triangular eyes
and a five-bladed tail fan. Everything is built as triangles; the right-hand side of each part is mirrored to the left, so
the model is exactly symmetric. Two roles: `creature_isopod_shell` (lilac-grey) and `creature_isopod_eye` (near black).

Rig: a root `body` bone for the back, belly and tail fan; per side and slot a 3-bone leg chain `leg<R|L><slot>_<0-2>` (hip to
knee, knee to ankle, ankle to foot; slot 0 is the front pair), hung from `body`; a 3-bone `antenna<R|L>_<0-2>` chain each; and
an `eye<R|L>` bone each. The mesh at rest is the static model's.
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

SLUG, GROUP = "giant_isopod", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
LENGTH_MM = 300.0
LEGS_PER_SIDE = 7
ROLE_SHELL, ROLE_EYE = "creature_isopod_shell", "creature_isopod_eye"

# Back
Y0 = 22.0                      # belly level
W0, H0 = 60.0, 54.0            # half-width and height of the back at its fullest
NOSE_Z, TAIL_Z = 128.0, -87.0  # front of the head shield, rear of the last plate
ZC = 20.0                      # where the back is fullest
ARC_SEGS = 22
ARC_LO, ARC_HI = -25.0, 205.0  # degrees; the back curls under past the horizon at both sides
PLATE_TUCK = 0.075             # how much smaller a plate is at its front edge than at its rear
FOLD_GAP_MM = 0.6
HEAD_END = 92.0
PEREON = [(HEAD_END - 20.0 * i, HEAD_END - 20.0 * (i + 1)) for i in range(LEGS_PER_SIDE)]
PLEON_Z = HEAD_END - 20.0 * LEGS_PER_SIDE      # -48
PLEON = [(PLEON_Z - 13.0 * i, PLEON_Z - 13.0 * (i + 1)) for i in range(3)]
HEAD_FRACS = [0.0, 0.04, 0.12, 0.25, 0.45, 0.7, 1.0]
PLATE_FRACS = [0.0, 0.25, 0.5, 0.75, 1.0]

# Limbs
TUBE_SIDES = 6
LEG_RADII = [3.4, 2.8, 2.0, 0.0]
ANTENNA_RADII = [1.6, 1.3, 1.0, 0.7, 0.0]
EYE_LIFT_MM = 3.0
LEG_BONES, ANTENNA_BONES = 3, 3
MAX_BIND_MM = 200.0

# Tail fan
FAN_Z0, FAN_LEN_MM, FAN_Y = -84.0, 66.0, 32.0
FAN_BLADES = [(0.0, 0.0, 1.0, 30.0), (12.0, 16.0, 0.94, 28.0), (22.0, 32.0, 0.84, 24.0)]   # base x, angle, length, width


def smoothstep_env(z: float) -> float:
    """How full the back is at z, from 0 at the nose to 1 at ZC and 0.3 at the tail."""
    if z >= ZC:
        p = min((z - ZC) / (NOSE_Z - ZC), 1.0)
        return max((1.0 - p ** 2.4) ** (1 / 2.4), 0.05)
    q = min((ZC - z) / (ZC - TAIL_Z), 1.0)
    return 0.3 + 0.7 * (1.0 - q ** 1.8) ** (1 / 1.8)


def plate_scale(index: int, frac: float) -> float:
    """1 at a plate's rear edge, 1 - PLATE_TUCK at its front edge (the head shield is not tucked)."""
    if index == 0:
        return 1.0
    return 1.0 - PLATE_TUCK * (1.0 - frac) ** 0.7 * 1.0


def surf(z: float, t_deg: float, scale: float = 1.0, lift: float = 0.0) -> tuple[float, float, float]:
    """A point on the back at z and arc angle t (0 = right rim, 90 = ridge), pushed out by `lift` mm."""
    f = smoothstep_env(z) * scale
    w, h = W0 * f, H0 * f
    t = math.radians(t_deg)
    ex, ey = math.cos(t), math.sin(t)
    cy = Y0 + 0.25 * h
    return (w * ex + lift * ex, cy + h * ey + lift * ey, z)


def tri(a, b, c, ref) -> tuple:
    """A triangle wound so its normal points away from `ref`."""
    u = (b[0] - a[0], b[1] - a[1], b[2] - a[2])
    v = (c[0] - a[0], c[1] - a[1], c[2] - a[2])
    n = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
    cen = ((a[0] + b[0] + c[0]) / 3 - ref[0], (a[1] + b[1] + c[1]) / 3 - ref[1], (a[2] + b[2] + c[2]) / 3 - ref[2])
    if n[0] * cen[0] + n[1] * cen[1] + n[2] * cen[2] < 0:
        return (a, c, b)
    return (a, b, c)


def mirror(tris: list[tuple]) -> list[tuple]:
    """The x-mirror image of triangles (winding reversed to stay outward)."""
    return [((-a[0], a[1], a[2]), (-c[0], c[1], c[2]), (-b[0], b[1], b[2])) for a, b, c in tris]


def stations() -> list[tuple[float, float, int]]:
    """(z, scale, plate index) from nose to tail; the first station of each later plate sits a fold's gap behind the last."""
    out: list[tuple[float, float, int]] = []
    plates = [(NOSE_Z, HEAD_END)] + PEREON + PLEON
    for i, (zf, zr) in enumerate(plates):
        fracs = HEAD_FRACS if i == 0 else PLATE_FRACS
        for fr in fracs:
            z = zf - (zf - zr) * fr - (FOLD_GAP_MM if (i > 0 and fr == 0.0) else 0.0)
            out.append((z, plate_scale(i, fr), i))
    return out


def back() -> list[tuple]:
    """The dorsal plates, the belly and the two end caps."""
    st = stations()
    rings = []
    for z, sc, _ in st:
        rings.append([surf(z, ARC_LO + (ARC_HI - ARC_LO) * j / ARC_SEGS, sc) for j in range(ARC_SEGS + 1)])
    out: list[tuple] = []
    for (z0, sc0, _), r0, (z1, sc1, _), r1 in zip(st, rings, st[1:], rings[1:]):
        for j in range(ARC_SEGS):
            ref0 = (0.0, Y0 + 0.2 * H0, (z0 + z1) / 2)
            out.append(tri(r0[j], r0[j + 1], r1[j], ref0))
            out.append(tri(r0[j + 1], r1[j + 1], r1[j], ref0))
        # the belly: right rim to left rim, facing down
        for tr in ((r0[0], r1[0], r0[-1]), (r0[-1], r1[0], r1[-1])):
            c = ((tr[0][0] + tr[1][0] + tr[2][0]) / 3, (tr[0][1] + tr[1][1] + tr[2][1]) / 3, (tr[0][2] + tr[1][2] + tr[2][2]) / 3)
            out.append(tri(*tr, ref=(c[0], c[1] + 50.0, c[2])))
    for ring, z in ((rings[0], st[0][0]), (rings[-1], st[-1][0])):
        centre = (0.0, sum(p[1] for p in ring) / len(ring), z)
        for j in range(ARC_SEGS):
            out.append(tri(ring[j], ring[j + 1], centre, (0.0, centre[1], z - (1 if z > 0 else -1) * 40.0)))
    return out


def tube(points: list[tuple[float, float, float]], radii: list[float]) -> list[tuple]:
    """A tapering tube along a polyline; a zero last radius closes it to a point. The first end stays open (buried)."""
    S = TUBE_SIDES
    rings = []
    prev_n = None
    for i, p in enumerate(points):
        nxt = points[min(i + 1, len(points) - 1)]
        prv = points[max(i - 1, 0)]
        tvec = [nxt[k] - prv[k] for k in range(3)]
        ln = math.sqrt(sum(c * c for c in tvec))
        tvec = [c / ln for c in tvec]
        ref = prev_n or ((0.0, 1.0, 0.0) if abs(tvec[1]) < 0.9 else (1.0, 0.0, 0.0))
        d = sum(ref[k] * tvec[k] for k in range(3))
        n = [ref[k] - d * tvec[k] for k in range(3)]
        ln = math.sqrt(sum(c * c for c in n))
        n = tuple(c / ln for c in n)
        prev_n = n
        b = (tvec[1] * n[2] - tvec[2] * n[1], tvec[2] * n[0] - tvec[0] * n[2], tvec[0] * n[1] - tvec[1] * n[0])
        r = radii[i]
        rings.append([tuple(p[k] + r * (math.cos(2 * math.pi * s / S) * n[k] + math.sin(2 * math.pi * s / S) * b[k])
                            for k in range(3)) for s in range(S)])
    out: list[tuple] = []
    for i in range(len(points) - 1):
        for s in range(S):
            a, b2 = rings[i][s], rings[i][(s + 1) % S]
            c, d2 = rings[i + 1][s], rings[i + 1][(s + 1) % S]
            if radii[i + 1] == 0.0:
                out.append(tri(a, b2, points[i + 1], points[i]))
            else:
                out.append(tri(a, b2, c, points[i]))
                out.append(tri(b2, d2, c, points[i]))
    return out


def rim(z: float) -> tuple[float, float]:
    """x and y of the right belly edge at z (the last station's scale is 1 within a plate's rear)."""
    p = surf(z, ARC_LO)
    return p[0], p[1]


def leg_points(index: int) -> list[tuple[float, float, float]]:
    zc = PEREON[index][0] - 10.0
    rx, ry = rim(zc)
    hip = (rx * 0.8, ry + 3.0, zc)
    knee = (rx * 0.8 + 18.0, ry * 0.5, zc - 5.0)
    ankle = (rx * 0.8 + 22.0, 9.0, zc - 10.0)
    tip = (rx * 0.8 + 13.0, 0.0, zc - 20.0)
    return [hip, knee, ankle, tip]


def leg(index: int) -> list[tuple]:
    return tube(leg_points(index), LEG_RADII)


def antenna_points() -> list[tuple[float, float, float]]:
    x0, y0, _ = surf(NOSE_Z - 8.0, 40.0, 1.0)
    pts = [(x0 - 4.0, y0 + 2.0, NOSE_Z - 8.0), (x0 + 3.0, y0, NOSE_Z + 6.0), (x0 + 12.0, y0 + 3.0, NOSE_Z + 16.0),
           (x0 + 22.0, y0 + 9.0, NOSE_Z + 20.0), (x0 + 32.0, y0 + 18.0, NOSE_Z + 21.5)]
    return pts


def antenna() -> list[tuple]:
    pts = antenna_points()
    return tube([pts[0], pts[1], pts[2], pts[3], pts[4]], ANTENNA_RADII)


def eye() -> list[tuple]:
    """A raised triangular eye on the right side of the head, point toward the nose and downward."""
    zs = NOSE_Z - 14.0
    a = surf(zs + 12.0, 40.0, 1.0, EYE_LIFT_MM * 0.3)
    b = surf(zs - 8.0, 70.0, 1.0, EYE_LIFT_MM * 0.3)
    c = surf(zs - 8.0, 8.0, 1.0, EYE_LIFT_MM * 0.3)
    mid = tuple((a[k] + b[k] + c[k]) / 3 for k in range(3))
    ctr = surf(zs - 2.0, 40.0, 1.0, EYE_LIFT_MM + 2.0)
    ctr = (ctr[0], ctr[1], mid[2])
    ref = (0.0, Y0 + 0.25 * H0 * smoothstep_env(zs), zs)
    return [tri(a, b, ctr, ref), tri(b, c, ctr, ref), tri(c, a, ctr, ref)]


def blade(base_x: float, angle_deg: float, length: float, width: float) -> list[tuple]:
    """A thin leaf-shaped fan blade, pointing back and outward (x and angle are for the right side)."""
    ang = math.radians(angle_deg)
    d = (math.sin(ang), -math.cos(ang))             # in (x, z)
    n = (math.cos(ang), math.sin(ang))
    L = length * FAN_LEN_MM
    prof = [(0.0, 0.0), (0.28, 0.5), (0.62, 0.5), (0.9, 0.3), (1.0, 0.0)]

    def p(u: float, v: float) -> tuple[float, float, float]:
        s = u * L
        x = base_x + d[0] * s + n[0] * v * width / 2
        z = FAN_Z0 + d[1] * s + n[1] * v * width / 2 * (-1.0 if False else 1.0)
        return (x, FAN_Y - 0.12 * s, z)
    pts = [p(u, w) for u, w in prof] + [p(u, -w) for u, w in reversed(prof[1:-1])]
    cen = tuple(sum(q[k] for q in pts) / len(pts) for k in range(3))
    thick = 1.4
    out: list[tuple] = []
    top = [(q[0], q[1] + thick, q[2]) for q in pts]
    bot = [(q[0], q[1] - thick, q[2]) for q in pts]
    ctop, cbot = (cen[0], cen[1] + thick + 1.6, cen[2]), (cen[0], cen[1] - thick - 1.6, cen[2])
    for i in range(len(pts)):
        j = (i + 1) % len(pts)
        out.append(tri(top[i], top[j], ctop, cen))
        out.append(tri(bot[i], bot[j], cbot, cen))
        out.append(tri(top[i], bot[i], top[j], cen))
        out.append(tri(bot[i], bot[j], top[j], cen))
    return out


def to_shape(tris: list[tuple]) -> bd.Compound:
    return bd.Compound([bd.Face(bd.Wire.make_polygon([bd.Vector(*v) for v in t], close=True)) for t in tris])


def side(sgn: int) -> str:
    return "R" if sgn > 0 else "L"


def leg_names(sgn: int, k: int) -> list[str]:
    return [f"leg{side(sgn)}{k}_{i}" for i in range(LEG_BONES)]


def antenna_names(sgn: int) -> list[str]:
    return [f"antenna{side(sgn)}_{i}" for i in range(ANTENNA_BONES)]


def eye_centre() -> tuple[float, float, float]:
    ts = eye()
    pts = [v for t in ts for v in t]
    return tuple(sum(p[k] for p in pts) / len(pts) for k in range(3))


def skeleton() -> Skeleton:
    """`body` (root); per leg a bone per segment (head at each joint, the last tail at the foot); per antenna three bones
    along its polyline; an eye bone each."""
    bones = [Bone("body", (0.0, Y0 + 10.0, -20.0), (0.0, Y0 + 10.0, 40.0))]
    for sgn in (1, -1):
        def at(p, sgn=sgn):
            return (float(sgn * p[0]), float(p[1]), float(p[2]))
        for k in range(LEGS_PER_SIDE):
            pts = leg_points(k)
            names = leg_names(sgn, k)
            for i in range(LEG_BONES):
                bones.append(Bone(names[i], at(pts[i]), at(pts[i + 1]), "body" if i == 0 else names[i - 1]))
        ap = antenna_points()
        # three bones over the five-point polyline: root to 2nd point, to 4th point, to the tip
        cuts = [0, 2, 3, 4]
        names = antenna_names(sgn)
        for i in range(ANTENNA_BONES):
            bones.append(Bone(names[i], at(ap[cuts[i]]), at(ap[cuts[i + 1]]), "body" if i == 0 else names[i - 1]))
        c = eye_centre()
        bones.append(Bone(f"eye{side(sgn)}", at(c), at((c[0], c[1] + 8.0, c[2])), "body"))
    return Skeleton(bones)


def parts_by_bone() -> list[tuple[list[tuple], str, object]]:
    """(triangles, role, binding) for every separately bound piece; the right-hand side first, then its mirror."""
    items: list[tuple[list[tuple], str, object]] = []
    body = back()
    for bx, ang, ln, wd in FAN_BLADES:
        b = blade(bx, ang, ln, wd)
        body += b
        if bx != 0.0:
            body += mirror(b)
    items.append((body, ROLE_SHELL, Rigid("body")))
    for sgn in (1, -1):
        m = (lambda t: t) if sgn > 0 else mirror
        for k in range(LEGS_PER_SIDE):
            items.append((m(leg(k)), ROLE_SHELL, Chain(leg_names(sgn, k))))
        items.append((m(antenna()), ROLE_SHELL, Chain(antenna_names(sgn))))
        items.append((m(eye()), ROLE_EYE, Rigid(f"eye{side(sgn)}")))
    return items


def solids(rig: bool = True) -> tuple[list[Solid], list[tuple], list[tuple]]:
    items = parts_by_bone()
    ss = [Solid(to_shape(t), r, b if rig else None, shading="smooth") for t, r, b in items]
    shell = [tr for t, r, _ in items if r == ROLE_SHELL for tr in t]
    eyes = [tr for t, r, _ in items if r == ROLE_EYE for tr in t]
    return ss, shell, eyes


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    ss, shell, eyes = solids()
    static, _, _ = solids(rig=False)
    skel = skeleton()
    expect_bone_count(skel, SLUG)
    expect(len(skel.bones) == 1 + 2 * (LEGS_PER_SIDE * LEG_BONES + ANTENNA_BONES + 1), f"{len(skel.bones)} bones")
    expect(all(skel.bone(n[0]).parent == "body" for sgn in (1, -1) for n in [antenna_names(sgn)] + [leg_names(sgn, k) for k in range(LEGS_PER_SIDE)]),
           "every limb chain hangs from the body")
    lo, hi = bbox_mm(bd.Compound([s.shape for s in ss]))
    expect(abs(hi[2] - lo[2] - LENGTH_MM) < 15.0, f"about 300 mm long: {hi[2] - lo[2]:.0f} mm")
    expect(abs(lo[1]) < 0.5, f"feet on Y=0, lowest point {lo[1]:.2f} mm")
    expect(abs(hi[2] + lo[2]) < 10.0, f"centred on Z: {lo[2]:.0f} to {hi[2]:.0f} mm")
    expect(abs(hi[0] + lo[0]) < 0.5, f"centred on X: {lo[0]:.1f} to {hi[0]:.1f} mm")
    allv = {(round(v[0], 2) + 0.0, round(v[1], 2) + 0.0, round(v[2], 2) + 0.0) for t in shell + eyes for v in t}
    unmatched = [v for v in allv if (round(-v[0], 2) + 0.0, v[1], v[2]) not in allv]
    expect(not unmatched, f"left-right symmetric: {len(unmatched)} vertices have no mirror image")
    feet = {v for t in shell for v in t if abs(v[1]) < 0.01}
    right, left = sum(1 for v in feet if v[0] > 1.0), sum(1 for v in feet if v[0] < -1.0)
    expect(right == LEGS_PER_SIDE and left == LEGS_PER_SIDE, f"seven legs a side: {right} right, {left} left foot points")
    expect(len(PEREON) == LEGS_PER_SIDE and len(PLEON) == 3, "seven leg plates and three tail plates")
    expect(hi[0] - lo[0] > 100.0 and hi[1] < 120.0, f"a broad, low body: {hi[0] - lo[0]:.0f} wide, {hi[1]:.0f} tall")
    rep = export_solids_glb(ss, d / f"{SLUG}.glb", "GiantIsopod", skeleton=skel)
    static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("GiantIsopod")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Giant isopod: a rigged 30 cm armoured crustacean in pale lilac-grey, with overlapping "
                   "dorsal plates, two large triangular eyes, two antennae, seven leg pairs and a fan tail. "
                   "A body root bone, a 3-bone chain per leg (leg<R|L><0-6>_<0-2>, front to back), per antenna "
                   "(antenna<R|L>_<0-2>) and an eye bone each (eyeR, eyeL). Front toward +Z, feet on Y=0, centred on X/Z. No script.",
        "tags": ["giant isopod", "isopod", "crustacean", "organic", "seabed", "deep sea", "rigged"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(hi[1]),
        "mount": "stands on the floor at Y=0, centred on X/Z, front toward +Z; rigged, no behaviour",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's two views (three-quarter from the front, side with the head to the left) and the top."""
    cams = [
        {"name": "concept_primary", "pos": [-0.26, 0.16, 0.30], "look_at": [0.0, 0.04, 0.0], "fov": 40.0},
        {"name": "concept_side", "pos": [0.8, 0.05, 0.0], "look_at": [0.0, 0.05, 0.0], "ortho": 0.26},
        {"name": "concept_top", "pos": [0.0, 0.8, 0.0001], "look_at": [0.0, 0.0, 0.0], "ortho": 0.38},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
