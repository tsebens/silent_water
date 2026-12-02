"""Sea cucumber (organics): a soft sausage-shaped body about 30 cm long, blunt warts in rows along the back and a ring of short tentacles at the front.

Concept #1248: assets/models/organics/sea_cucumber/concept/. Rigged: a spine of six bones (spine0 at the tail to spine5 at the head); the mouth and tentacles ride the head bone. Frame (organics,
asset_process.md section 1): Y up, underside on Y=0, centred on X/Z, the tentacle end toward +Z.

The body is a lofted ring surface along Z: a flattened-bottom superellipse section whose size follows a rounded profile,
fuller behind the middle. The front is cut short and closed by a recessed dark mouth, ringed by tentacles (thin tapering
three-sided tubes splayed forward and outward). The warts are low rounded frusta in two rows on the back and one low
row on each flank. Solids are open shells of triangles (nothing boolean-unioned), smooth-shaded.
Roles: creature_shell (rust-brown body), organic_ochre (tentacles), organic_cavity (mouth).
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count

SLUG, GROUP = "sea_cucumber", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
SPINE_BONES = 6
MAX_BIND_MM = 200.0
LENGTH_MM = 300.0
BODY, TENT, MOUTH = "cucumber_body", "cucumber_tentacle", "cucumber_mouth"
SIDES, RINGS = 28, 30
Z0, Z1 = -144.0, 124.0          # body ends (the rounded back and the cut front); the tentacles reach to about +150
HALF_W, HEIGHT = 44.0, 72.0     # widest half-width, full height at the fullest
EXP = 2.6                       # superellipse exponent: above 2 squares the section, flat underside
MOUTH_DENT = 16.0
TENTACLES = 20
TENT_LEN, TENT_R = 32.0, 6.0


def profile(t: float) -> float:
    """Section scale at t in 0..1 along the body: rounded back, full middle, slightly narrower at the mouth."""
    e = abs(2.0 * t - 1.0)
    return math.sqrt(max(1.0 - e ** 3.2, 0.0)) * (1.0 + 0.06 * (0.5 - t)) 


def section(t: float, th: float) -> tuple[float, float]:
    """(x, y) of the body surface at t and angle th (0 = up); the section sits on Y=0."""
    s = profile(t)
    c, sn = math.cos(th), math.sin(th)
    k = lambda v: math.copysign(abs(v) ** (2.0 / EXP), v)
    # the back is a little fuller than the belly
    return HALF_W * s * k(sn), HEIGHT * s * 0.5 * (1.0 + k(c))


def body_point(t: float, th: float) -> np.ndarray:
    x, y = section(t, th)
    return np.array([x, y, Z0 + (Z1 - Z0) * t])


def face(a, b, c, inside) -> bd.Face:
    a, b, c = (np.asarray(p, float) for p in (a, b, c))
    n = np.cross(b - a, c - a)
    if np.dot(n, (a + b + c) / 3.0 - np.asarray(inside, float)) < 0:
        b, c = c, b
    return bd.Face(bd.Wire.make_polygon([bd.Vector(*a), bd.Vector(*b), bd.Vector(*c)], close=True))


T_END = 0.985
T_FRONT = 0.93        # where the body is cut; the mouth closes it


def body_faces() -> tuple[list[bd.Face], list[bd.Face], np.ndarray]:
    ts = [0.012 + (T_FRONT - 0.012) * (k / RINGS) ** 0.85 for k in range(RINGS + 1)]
    ths = [2 * math.pi * j / SIDES for j in range(SIDES)]
    rings = [[body_point(t, th) for th in ths] for t in ts]
    axis = lambda t: np.array([0.0, HEIGHT * profile(t) * 0.5, Z0 + (Z1 - Z0) * t])
    body, mouth = [], []
    for k in range(RINGS):
        ref = axis(ts[k])
        for j in range(SIDES):
            j2 = (j + 1) % SIDES
            a, b, c, d = rings[k][j], rings[k][j2], rings[k + 1][j2], rings[k + 1][j]
            body += [face(a, b, c, ref), face(a, c, d, ref)]
    # back cap
    back = np.array([0.0, HEIGHT * profile(ts[0]) * 0.5, Z0 + (Z1 - Z0) * 0.0])
    for j in range(SIDES):
        body.append(face(rings[0][j], rings[0][(j + 1) % SIDES], back, axis(ts[0]) + np.array([0, 0, 20.0])))
    # front mouth: a recessed centre
    last = rings[-1]
    centre = axis(ts[-1]) + np.array([0.0, 0.0, -MOUTH_DENT])
    lip = [centre + (p - axis(ts[-1])) * 0.6 + np.array([0, 0, -MOUTH_DENT * 0.3]) for p in last]
    for j in range(SIDES):
        j2 = (j + 1) % SIDES
        ref = axis(ts[-1]) + np.array([0, 0, -40.0])
        body += [face(last[j], last[j2], lip[j2], ref), face(last[j], lip[j2], lip[j], ref)]
        mouth.append(face(lip[j], lip[j2], centre, ref))
    return body, mouth, np.array(ts)


def wart(base: np.ndarray, normal: np.ndarray, r0: float, r1: float, h: float) -> list[bd.Face]:
    """A blunt frustum (hexagonal, rounded by the smooth shading) standing on `base`, along `normal`."""
    n = normal / np.linalg.norm(normal)
    u = np.cross(n, [0.0, 0.0, 1.0] if abs(n[2]) < 0.9 else [1.0, 0.0, 0.0])
    u /= np.linalg.norm(u)
    v = np.cross(n, u)
    ring = lambda r, off: [base + n * off + r * (math.cos(i * math.pi / 3) * u + math.sin(i * math.pi / 3) * v) for i in range(6)]
    low, mid, high = ring(r0, -2.5), ring(r0 * 0.9 + r1 * 0.1, h * 0.45), ring(r1, h * 0.85)
    inside = base - n * 3.0
    cap = base + n * h
    out = []
    for lo_r, hi_r in ((low, mid), (mid, high)):
        for i in range(6):
            j = (i + 1) % 6
            out += [face(lo_r[i], lo_r[j], hi_r[j], inside), face(lo_r[i], hi_r[j], hi_r[i], inside)]
    out += [face(high[i], high[(i + 1) % 6], cap, inside) for i in range(6)]
    return out


def warts() -> list[bd.Face]:
    out: list[bd.Face] = []
    # (angle from up, along-body count, size scale): two back rows, two flank rows
    rows = [(-24.0, 9, 1.0), (24.0, 9, 1.0), (-62.0, 7, 0.75), (62.0, 7, 0.75)]
    for ri, (deg, count, scale) in enumerate(rows):
        for i in range(count):
            t = 0.12 + 0.75 * (i + (0.5 if ri % 2 else 0.0)) / count
            th = math.radians(deg)
            p = body_point(t, th)
            e = 0.004
            tan_t = body_point(t + e, th) - body_point(t - e, th)
            tan_s = body_point(t, th + e) - body_point(t, th - e)
            n = np.cross(tan_t, tan_s)
            if np.dot(n, p - np.array([0.0, HEIGHT * profile(t) * 0.5, p[2]])) < 0:
                n = -n
            size = scale * (0.55 + 0.45 * math.sin(math.pi * t))
            out += wart(p, n, 6.5 * size, 3.6 * size, 8.0 * size)
    # a ragged crest of larger warts down the very back
    for i in range(7):
        t = 0.15 + 0.7 * i / 6
        p = body_point(t, 0.0)
        out += wart(p, np.array([0.0, 1.0, 0.0]), 6.0, 3.2, 8.5 * (0.6 + 0.4 * math.sin(math.pi * t)))
    return out


def tentacles() -> list[bd.Face]:
    """A ring of thin tapering three-sided tubes round the mouth, each splayed forward and outward with a bend."""
    out: list[bd.Face] = []
    last_t = T_FRONT
    ctr = np.array([0.0, HEIGHT * profile(last_t) * 0.5, Z0 + (Z1 - Z0) * last_t])
    for i in range(TENTACLES):
        th = 2 * math.pi * i / TENTACLES + 0.2
        base = body_point(last_t, th) * 0.94 + ctr * 0.06
        base[2] = ctr[2] - 3.0
        radial = np.array([math.sin(th), math.cos(th) - 0.0, 0.0])
        radial = np.array([base[0], base[1] - ctr[1], 0.0])
        radial /= max(np.linalg.norm(radial), 1e-6)
        length = TENT_LEN * (0.8 + 0.4 * ((i * 7) % 5) / 4)
        pts = []
        for k in range(4):
            f = k / 3
            pts.append(base + np.array([0, 0, 1.0]) * length * f * 0.9 + radial * (length * 0.45 * f ** 1.6) * (1.3 if i % 2 else 0.8))
        pts = [np.array([q[0], max(q[1], TENT_R + 1.0), q[2]]) for q in pts]
        out += tube(pts, TENT_R)
    return out


def tube(pts: list[np.ndarray], r0: float) -> list[bd.Face]:
    """A tapering three-sided tube along a polyline, closed at the tip."""
    rings = []
    for k, p in enumerate(pts):
        d = pts[min(k + 1, len(pts) - 1)] - pts[max(k - 1, 0)]
        d = d / np.linalg.norm(d)
        u = np.cross(d, [0.0, 1.0, 0.0])
        u /= np.linalg.norm(u)
        v = np.cross(d, u)
        r = r0 * (1.0 - 0.8 * k / (len(pts) - 1))
        rings.append([p + r * (math.cos(a) * u + math.sin(a) * v) for a in (0.0, 2 * math.pi / 3, 4 * math.pi / 3)])
    out = []
    for k in range(len(rings) - 1):
        ref = (pts[k] + pts[k + 1]) / 2
        for i in range(3):
            j = (i + 1) % 3
            a, b, c, d = rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]
            out += [face(a, b, c, ref), face(a, c, d, ref)]
    tip = pts[-1] + (pts[-1] - pts[-2]) * 0.4
    out += [face(rings[-1][i], rings[-1][(i + 1) % 3], tip, pts[-1]) for i in range(3)]
    out += [face(rings[0][(i + 1) % 3], rings[0][i], pts[0], pts[1]) for i in range(3)]
    return out


def spine_names() -> list[str]:
    return [f"spine{i}" for i in range(SPINE_BONES)]


def skeleton() -> Skeleton:
    """SPINE_BONES bones of equal length along the body axis from the tail to the head (the mouth)."""
    ts = [0.012, T_FRONT]
    line = [[0.0, HEIGHT * profile(0.5) * 0.3, Z0 + (Z1 - Z0) * t] for t in ts]
    return Skeleton(lay_chain("spine", line, SPINE_BONES))


def solids() -> tuple[list[Solid], Skeleton, list[Solid]]:
    body, mouth, _ = body_faces()
    tent = tentacles()
    chain = Chain(spine_names())
    head = Rigid(spine_names()[-1])
    parts = [(body + warts(), BODY, chain), (mouth, MOUTH, head), (tent, TENT, head)]
    return ([Solid(bd.Compound(f), r, b, shading="smooth") for f, r, b in parts], skeleton(),
            [Solid(bd.Compound(f), r, shading="smooth") for f, r, _ in parts])


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts, skel, static = solids()
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 0.5, f"underside on Y=0, lowest point {lo[1]:.2f} mm")
    expect(abs((hi[2] - lo[2]) - LENGTH_MM) < 25.0, f"about 30 cm long: {hi[2] - lo[2]:.0f} mm")
    expect(abs(hi[2] + lo[2]) < 25.0, f"centred on Z: {lo[2]:.0f}..{hi[2]:.0f}")
    expect(abs(hi[0] + lo[0]) < 4.0, f"centred on X: {lo[0]:.1f}..{hi[0]:.1f}")
    mlo, mhi = bbox_mm(parts[1].shape)
    expect(mlo[2] > 0.0 and abs(hi[2] - lo[2] - LENGTH_MM) < 25.0, f"the mouth is toward +Z, at {mlo[2]:.0f}..{mhi[2]:.0f} mm")
    expect(hi[1] < 0.35 * (hi[2] - lo[2]), f"low and long: {hi[1]:.0f} mm tall against {hi[2] - lo[2]:.0f} mm")
    expect_bone_count(skel, SLUG)
    expect(skel.names() == spine_names(), f"bones: {skel.names()}")
    expect(all(skel.bone(n).parent == (None if i == 0 else f"spine{i - 1}") for i, n in enumerate(skel.names())), "one chain, tail to head")
    expect(skel.bone("spine0").head[2] < skel.bone("spine5").tail[2], "the spine runs tail to head, toward +Z")
    expect(all(b.head[1] > 0.0 for b in skel.bones), "the spine lies inside the body above the floor")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "SeaCucumber", skeleton=skel)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("SeaCucumber")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Sea cucumber: a 30 cm soft rust-brown sausage-shaped body, smooth-shaded, with rows of blunt warts "
                   "along the back and flanks and a ring of short ochre tentacles round a dark mouth at the +Z end. Lies on the "
                   "floor at Y=0, centred on X/Z. Rigged: a six-bone spine, tail to head. No script.",
        "tags": ["sea cucumber", "holothurian", "organic", "creature", "seabed", "rigged"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(hi[1]),
        "mount": "lies on the floor at Y=0, centred on X/Z, tentacles toward +Z",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's two views (three-quarter from the front, side), the front and the top."""
    cams = [
        {"name": "concept_primary", "pos": [0.28, 0.2, 0.4], "look_at": [0.0, 0.03, 0.0], "fov": 40.0},
        {"name": "concept_side", "pos": [0.7, 0.04, 0.0], "look_at": [0.0, 0.035, 0.0], "ortho": 0.4},
        {"name": "front", "pos": [0.0, 0.05, 0.7], "look_at": [0.0, 0.035, 0.0], "ortho": 0.25},
        {"name": "top", "pos": [0.0, 0.7, 0.0001], "look_at": [0.0, 0.0, 0.0], "ortho": 0.4},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
