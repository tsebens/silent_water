"""moray_eel: a smooth-shaded moray eel about 1.2 m long (organics; M26.54, concept #1237). No script. Rigged (M26.55).

Skeleton: `spine0`..`spine7` from the head to the tail root along the body's S, then `tail` as the last spine child, so
`SwimTuning` fits; `jaw` hinges on `spine0` and carries the lower jaw and its teeth. The body, the ribbon fin, the head
shell and the blotches are weighted along the spine and tail; the eyes and the upper teeth are rigid on `spine0`, the
dark mouth wedge takes half jaw, half `spine0`. There is no gill bone (the mesh has no gill). Rest pose and triangle
count are those of the static mesh.

Brief: a long thick snake-like body, a continuous ribbon fin along the back and round the tail, a blunt head with an
open mouth and small teeth, and mottled green-brown colour blocking. Centred on the origin (bounding box), Y up, nose
toward +Z. The body is straight apart from a gentle S in X behind the head, so it is easy to skin.

Palette roles, per asset (M28.13, no new swatch): `moray_skin` (the green-brown body and head, smooth skin with a mottling
mask), `moray_mottle` (the blotches), `moray_fin` (the ribbon fin), `moray_mouth`, `moray_tooth` and `moray_eye`.

The body is a ruled loft of elliptical rings along Z. The fin is a second loft of thin tall ellipses whose top is the
dorsal edge and whose bottom is the ventral edge, so round the tail it wraps both sides. The head is an upper half-ellipse
loft and a lower jaw sloping open, with a dark wedge between them.
"""
import math

import build123d as bd

import numpy as np

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, Weighted, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count

SLUG, GROUP = "moray_eel", "organics"
USES: list[str] = []
LENGTH = 1200.0
MAX_TRIANGLES = 8000
RING = 20
# body: (z, half width, half height), tail to head, in mm
BODY = [(-600.0, 5.0, 12.0), (-500.0, 12.0, 28.0), (-300.0, 26.0, 48.0), (-50.0, 38.0, 56.0),
        (200.0, 42.0, 56.0), (360.0, 40.0, 54.0)]
S_AMP, S_LEN, S_END = 30.0, 1000.0, 340.0   # the gentle S in X, fading out before the head
# fin: (z, bottom y, top y), tail tip to head end; the half thickness
FIN = [(-600.0, -14.0, 14.0), (-540.0, -40.0, 42.0), (-440.0, -30.0, 62.0), (-250.0, -12.0, 90.0), (0.0, 20.0, 96.0),
       (250.0, 38.0, 88.0), (330.0, 48.0, 60.0)]
FIN_T = 4.0
# head upper: (z, half width, height above the mouth line); lower jaw: (z, half width, depth below it)
MOUTH_Y = -12.0
UPPER = [(340.0, 40.0, 66.0), (420.0, 42.0, 62.0), (500.0, 36.0, 46.0), (570.0, 24.0, 30.0), (600.0, 12.0, 16.0)]
LOWER = [(400.0, 40.0, 30.0), (460.0, 38.0, 30.0), (520.0, 30.0, 22.0), (570.0, 20.0, 14.0), (590.0, 10.0, 8.0)]
GAPE = 38.0                   # how far the lower jaw tip drops below the mouth line
JAW_Z0 = 400.0
EYE_R, EYE_Z = 8.0, 480.0
SPINE_BONES = 8
HEAD_Z, TAIL_ROOT_Z, TAIL_END_Z = 600.0, -480.0, -600.0   # pre-centring z: spine at the snout; tail bone start; tail tip
MAX_BIND_MM = 200.0


def _cr(p0: float, p1: float, p2: float, p3: float, t: float) -> float:
    return 0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3)


def _interp(table: list[tuple[float, ...]], z: float) -> tuple[float, ...]:
    """The table's values at z on a Catmull-Rom curve; column 0 is z, ascending."""
    s = table
    for i in range(len(s) - 1):
        if s[i][0] <= z <= s[i + 1][0]:
            a, b = s[max(i - 1, 0)], s[min(i + 2, len(s) - 1)]
            t = (z - s[i][0]) / (s[i + 1][0] - s[i][0])
            return tuple(_cr(a[k], s[i][k], s[i + 1][k], b[k], t) for k in range(1, len(s[0])))
    raise ValueError(f"z {z} is outside the table")


def _zs(table: list[tuple[float, ...]], step: float) -> list[float]:
    lo, hi = table[0][0], table[-1][0]
    n = max(int((hi - lo) / step), 2)
    return [lo + (hi - lo) * i / n for i in range(n + 1)]


def _cx(z: float) -> float:
    """The body's centre line in X: a gentle S that fades to nothing at the head."""
    fade = max(0.0, min(1.0, (S_END - z) / 200.0))
    return S_AMP * math.sin(2 * math.pi * (z + 600.0) / S_LEN) * fade


def _ellipse(cx: float, cy: float, cz: float, a: float, b: float, n: int = RING) -> bd.Wire:
    pts = [bd.Vector(cx + a * math.cos(2 * math.pi * k / n), cy + b * math.sin(2 * math.pi * k / n), cz)
           for k in range(n)]
    return bd.Wire.make_polygon(pts, close=True)


def _half(cx: float, cy: float, cz: float, a: float, b: float, up: bool) -> bd.Wire:
    n = RING // 2
    pts = []
    for k in range(n + 1):
        t = math.pi * k / n
        pts.append(bd.Vector(cx + a * math.cos(t), cy + (b if up else -b) * math.sin(t) ** 0.8, cz))
    return bd.Wire.make_polygon(pts, close=True)


def _body() -> bd.Shape:
    rings = []
    for z in _zs(BODY, 40.0):
        hw, hh = _interp(BODY, z)
        rings.append(_ellipse(_cx(z), 0.0, z, hw, hh))
    return bd.Solid.make_loft(rings, ruled=True)


def _fin() -> bd.Shape:
    rings = []
    for z in _zs(FIN, 40.0):
        lo, hi = _interp(FIN, z)
        rings.append(_ellipse(_cx(z), (lo + hi) / 2, z, FIN_T, (hi - lo) / 2))
    return bd.Solid.make_loft(rings, ruled=True)


def _upper() -> bd.Shape:
    return bd.Solid.make_loft([_half(0.0, MOUTH_Y, z, *_interp(UPPER, z), True) for z in _zs(UPPER, 30.0)], ruled=True)


def _drop(z: float) -> float:
    return GAPE * max(0.0, (z - JAW_Z0) / (LOWER[-1][0] - JAW_Z0)) ** 1.3


def _lower() -> bd.Shape:
    return bd.Solid.make_loft([_half(0.0, MOUTH_Y - _drop(z), z, *_interp(LOWER, z), False) for z in _zs(LOWER, 30.0)],
                              ruled=True)


def _cavity() -> bd.Shape:
    """The dark wedge between the jaws."""
    rings = []
    for z in _zs([(JAW_Z0 + 30.0,), (LOWER[-1][0] - 6.0,)], 30.0):
        hw = _interp(LOWER, z)[0] * 0.8
        gap = _drop(z) + 4.0
        rings.append(_ellipse(0.0, MOUTH_Y - gap / 2 + 2.0, z, hw, gap / 2 + 2.0))
    return bd.Solid.make_loft(rings, ruled=True)


def _tooth(x: float, y: float, z: float, down: bool) -> bd.Shape:
    c = bd.Solid.make_loft([_ellipse(0.0, 0.0, 0.0, 3.0, 3.0, 5), _ellipse(0.0, 0.0, 12.0, 0.4, 0.4, 5)], ruled=True)
    return at(c, x=x, y=y, z=z, rx=90.0 if down else -90.0)


def _blotches() -> list[bd.Shape]:
    out: list[bd.Shape] = []
    z = -560.0
    i = 0
    while z < 400.0:
        if z > 340.0:
            hw, hh = _interp(UPPER, min(z, 590.0))[0], 0.0
        else:
            hw, hh = _interp(BODY, z)
        for ang in ([-62.0, 20.0, 80.0] if i % 2 == 0 else [-20.0, 50.0, -85.0]):
            a = math.radians(ang)
            r = 15.0 if i % 3 else 11.0
            if z > 340.0:
                continue
            x = _cx(z) + (hw - 8.0) * math.sin(a)
            y = (hh - 8.0) * math.cos(a)
            k = r * (0.4 + 0.6 * min(1.0, hw / 40.0))
            out.append(at(bd.Solid.make_loft([_ellipse(x, y, z - 1.5 * k, 0.3 * k, 0.3 * k, 6), _ellipse(x, y, z, k, k, 6),
                                              _ellipse(x, y, z + 1.5 * k, 0.3 * k, 0.3 * k, 6)], ruled=True)))
        z += 55.0
        i += 1
    return out


def _skeleton(dx: float, dy: float, dz: float) -> Skeleton:
    """The eel's bones in the final (centred) frame."""
    line = [(_cx(z) + dx, dy, z + dz) for z in np.linspace(HEAD_Z, TAIL_ROOT_Z, 40)]
    spine = lay_chain("spine", line, SPINE_BONES)
    last = spine[-1]
    tail = Bone("tail", last.tail, (_cx(TAIL_END_Z) + dx, dy, TAIL_END_Z + dz), last.name)
    jaw = Bone("jaw", (dx, MOUTH_Y + dy, JAW_Z0 + dz), (dx, MOUTH_Y - GAPE + dy, LOWER[-1][0] + dz), "spine0")
    return Skeleton(spine + [tail, jaw])


def solids() -> tuple[list[Solid], Skeleton, list[Solid]]:
    spine = [f"spine{i}" for i in range(SPINE_BONES)]
    along = Chain(spine + ["tail"])
    parts: list = [(_body(), "moray_skin", along), (_fin(), "moray_fin", along), (_upper(), "moray_skin", along),
                   (_lower(), "moray_skin", Rigid("jaw")),
                   (_cavity(), "moray_mouth", Weighted({"jaw": 0.5, "spine0": 0.5}))]
    for b in _blotches():
        parts.append((b, "moray_mottle", along))
    for z in (430.0, 465.0, 500.0, 535.0, 565.0):
        w = _interp(UPPER, z)[0]
        for side in (1, -1):
            parts.append((_tooth(side * (w - 7.0), MOUTH_Y + 1.0, z, True), "moray_tooth", Rigid("spine0")))
            lw = _interp(LOWER, z + 15.0)[0]
            parts.append((_tooth(side * (lw - 8.0), MOUTH_Y - _drop(z + 15.0) - 1.0, z + 15.0, False), "moray_tooth",
                          Rigid("jaw")))
    for side in (1, -1):
        w = _interp(UPPER, EYE_Z)[0]
        parts.append((at(bd.Sphere(EYE_R), x=side * (w - 5.0), y=MOUTH_Y + 24.0, z=EYE_Z), "moray_eye", Rigid("spine0")))
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    d = [-(lo[i] + hi[i]) / 2 for i in range(3)]
    parts = [(at(p, x=d[0], y=d[1], z=d[2]), r, b) for p, r, b in parts]
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    skel = _skeleton(*d)
    length = hi[2] - lo[2]
    expect(0.9 * LENGTH <= length <= 1.1 * LENGTH, f"moray eel {length:.0f} mm long; the brief says about {LENGTH:.0f}")
    expect(all(abs(lo[i] + hi[i]) < 1.0 for i in range(3)), f"moray eel bounds {lo}..{hi} are not centred on the origin")
    expect(hi[0] - lo[0] < 0.25 * length, "a straight, slim body: its width is under a quarter of its length")
    expect(hi[1] - lo[1] < 0.3 * length, "a slim body: its height is under 30% of its length")
    head = bbox_mm(parts[2][0])
    expect(head[1][2] > hi[2] - 1.0, "the head is the +Z end")
    eyes = [p for p, r, _ in parts if r == "moray_eye"]
    expect(len(eyes) == 2, "two eyes")
    expect(skel.names()[:SPINE_BONES] == spine and skel.bone("tail").parent == spine[-1], "the tail bone is the last spine child")
    expect(abs(skel.bone("tail").tail[2] - lo[2]) < 1.0, "the tail bone ends at the tail tip")
    expect(abs(skel.bone("spine0").head[2] - hi[2]) < 1.0, "the spine starts at the snout")
    expect(skel.bone("jaw").parent == "spine0" and skel.bone("jaw").head[2] > 0, "the jaw hinges on the head bone")
    return ([Solid(p, r, b, shading="smooth") for p, r, b in parts], skel, [Solid(p, r, shading="smooth") for p, r, _ in parts])


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    bound, skel, static = solids()
    expect_bone_count(skel, SLUG)
    rep = export_solids_glb(bound, d / f"{SLUG}.glb", "MorayEel", skeleton=skel, smooth_tol_mm=0.4, smooth_ang=0.4)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static, smooth_tol_mm=0.4, smooth_ang=0.4)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("MorayEel")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Smooth-shaded moray eel, about 1.2 m long: long thick green-brown mottled body with a gentle S, "
                   "a ribbon fin along the back and round the tail, a blunt head with an open toothed mouth. "
                   "Skinned to an 8-bone spine, a tail bone and a jaw bone. No script.",
        "tags": ["moray eel", "moray", "eel", "fish", "creature", "organic", "reef", "rigged"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [1200.0, 200.0],
        "mount": "centred on the origin, Y up, nose toward +Z",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}
