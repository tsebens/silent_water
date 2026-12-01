"""angelfish: a smooth-shaded angelfish (organics), rigged (M26.18, concept #1224). No script.

Skeleton: spine0..spine4 from just behind the eye to the tail root, then `tail` (the fin) as the last spine child,
named as the herring's so `SwimTuning` fits; `dorsal`, `anal`, `pectoral_l/r` and `pelvic_l/r` are rigid fins parented
to the spine bone they root on. The body and bands are weighted along the spine and tail, the tail fin along spine4 and
`tail`; eyes and mouth follow spine0. The look and triangle count at rest are those of the static fish.

Brief: about 30 cm nose to tail, centred on the origin, Y up, nose toward +Z. A tall flat disc body in yellow with five
blue bands, tall swept-back dorsal and anal fins edged in blue, a forked tail, small pectoral fins, two long pelvic
filaments, a round eye and a small mouth. Palette roles only: `fish_yellow`, `fish_blue` (new swatch), `fish_white`
and `trim_black`. All solids are smooth-shaded.

Bands are thin lofts of the body's own sections, pushed out a little. Fins are two stacked plates: blue, then a smaller
and thicker yellow one inside it so the blue shows as an edge.
"""
import math

import numpy as np
import build123d as bd

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count

SLUG, GROUP = "angelfish", "organics"
USES: list[str] = []
LENGTH = 300.0
MAX_TRIANGLES = 8000
HEAD_Z, TAIL_ROOT_Z, TAIL_END_Z = 95.0, -85.0, -165.0   # spine runs head to tail root (pre-centring z); the tail bone to the fin's tip
SPINE_BONES = 5
MAX_BIND_MM = 120.0      # the disc body is 88 mm each side of the spine
# (z, half height, half width), nose to tail root (mm, before centring)
SECTIONS = [(130.0, 3.0, 3.0), (125.0, 20.0, 10.0), (105.0, 48.0, 17.0), (80.0, 72.0, 22.0), (45.0, 88.0, 24.0),
            (10.0, 88.0, 24.0), (-25.0, 70.0, 20.0), (-55.0, 38.0, 13.0), (-75.0, 18.0, 8.0), (-85.0, 14.0, 6.0)]
RING = 20
# blue bands (z from, z to), nose to tail
BANDS = [(96.0, 108.0), (62.0, 80.0), (26.0, 44.0), (-8.0, 10.0), (-42.0, -26.0)]
BLUE_PUSH = 1.3
FIN_T = 3.0
# fin outlines (y, z), closed; rounded by Chaikin cutting
DORSAL_PTS = [(70, 62), (80, 72), (98, 58), (118, 32), (134, 0), (142, -35), (143, -72), (130, -62), (115, -50),
              (102, -38), (92, -28), (86, -18), (70, -20)]
ANAL_PTS = [(-66, 46), (-75, 50), (-92, 38), (-108, 15), (-120, -15), (-128, -45), (-128, -72), (-116, -56),
            (-102, -42), (-92, -32), (-84, -25), (-66, -20)]
TAIL_PTS = [(10, -72), (28, -98), (42, -130), (46, -162), (30, -168), (14, -155), (0, -148), (-14, -155), (-30, -168),
            (-46, -162), (-42, -130), (-28, -98), (-10, -72)]
PECT_PTS = [(-4, 70), (-14, 66), (-30, 52), (-32, 40), (-22, 38), (-8, 52)]
PECT_TOE_DEG = 9.0   # the pectoral's rest yaw, tail edge out from the flank, so the swim's inward swing stops at the body
PECT_ROOT_Z = 70.0    # PECT_PTS[0].z: the fin turns about its root
PECT_ROOT_X = 25.0    # on the flank (the body is 22 to 24 mm half-wide there, the fin 4 mm thick), not inside it
PELVIC_PTS = [(-80, 50), (-110, 40), (-140, 22), (-138, 14), (-115, 24), (-84, 36)]


def _lerp_section(z: float) -> tuple[float, float]:
    for (z0, h0, w0), (z1, h1, w1) in zip(SECTIONS, SECTIONS[1:]):
        if z1 <= z <= z0:
            t = (z0 - z) / (z0 - z1)
            return h0 + (h1 - h0) * t, w0 + (w1 - w0) * t
    raise ValueError(f"z {z} is outside the body")


def _ring(z: float, hh: float, hw: float) -> bd.Wire:
    pts = [bd.Vector(hw * math.cos(2 * math.pi * k / RING), hh * math.sin(2 * math.pi * k / RING), z) for k in range(RING)]
    return bd.Wire.make_polygon(pts, close=True)


def _band(z_from: float, z_to: float, push: float) -> bd.Shape:
    """Samples every ~6 mm and at each body section inside the range, so the band never cuts a corner of the body."""
    n = max(2, int(abs(z_from - z_to) / 6.0) + 1)
    zs = {z_from + (z_to - z_from) * i / (n - 1) for i in range(n)}
    zs |= {z for z, _, _ in SECTIONS if min(z_from, z_to) < z < max(z_from, z_to)}
    return bd.Solid.make_loft([_ring(z, *(v + push for v in _lerp_section(z))) for z in sorted(zs, reverse=True)], ruled=True)


def _chaikin(pts: list[tuple[float, float]], rounds: int = 2) -> list[tuple[float, float]]:
    for _ in range(rounds):
        out: list[tuple[float, float]] = []
        for i, p in enumerate(pts):
            q = pts[(i + 1) % len(pts)]
            out += [(0.75 * p[0] + 0.25 * q[0], 0.75 * p[1] + 0.25 * q[1]), (0.25 * p[0] + 0.75 * q[0], 0.25 * p[1] + 0.75 * q[1])]
        pts = out
    return pts


def _plate(pts: list[tuple[float, float]], thick: float) -> bd.Shape:
    """A plate in the YZ plane from (y, z) points, `thick` about X=0."""
    face = bd.Face(bd.Wire.make_polygon([bd.Vector(0, y, z) for y, z in pts], close=True))
    return at(bd.extrude(face, amount=thick, dir=(1, 0, 0)), x=-thick / 2)


def _fin_layers(pts: list[tuple[float, float]], inner: float = 0.8, base: str = "angelfish_fin_blue", top: str = "angelfish_fin_yellow") -> list[tuple[bd.Shape, str]]:
    pts = _chaikin(pts)
    cy = sum(p[0] for p in pts) / len(pts)
    cz = sum(p[1] for p in pts) / len(pts)
    shrunk = [(cy + (y - cy) * inner, cz + (z - cz) * inner) for y, z in pts]
    return [(_plate(pts, FIN_T), base), (_plate(shrunk, FIN_T + 1.0), top)]


def _paired(pts: list[tuple[float, float]], root_x: float, lean: float) -> list[list[tuple[bd.Shape, str]]]:
    """A yellow fin on each side: its root at (root_x, pts[0].y), leaning outward by `lean` degrees about Z."""
    y0 = pts[0][0]
    sides = []
    for side in (1, -1):
        sides.append([(at(at(at(s, y=-y0), rz=side * lean), x=side * root_x, y=y0), r)
                      for s, r in _fin_layers(pts, 0.8, "angelfish_fin_yellow", "angelfish_fin_yellow")])
    return sides


def _toe(x: float, z: float, side: int, root_x: float) -> tuple[float, float]:
    """A point (x, z) turned about the pectoral root by the toe-out angle, as `at(..., ry=)` turns a solid."""
    a = math.radians(-side * PECT_TOE_DEG)
    ux, uz = x - side * root_x, z - PECT_ROOT_Z
    return (side * root_x + ux * math.cos(a) + uz * math.sin(a), PECT_ROOT_Z - ux * math.sin(a) + uz * math.cos(a))


def _skeleton(dx: float, dy: float, dz: float) -> Skeleton:
    """The angelfish's bones in the final (centred) frame."""
    spine = lay_chain("spine", [(dx, dy, HEAD_Z + dz), (dx, dy, TAIL_ROOT_Z + dz)], SPINE_BONES)
    bones = spine + [Bone("tail", spine[-1].tail, (dx, dy, TAIL_END_Z + dz), spine[-1].name)]

    def host(z: float) -> str:
        return next((b.name for b in spine if b.tail[2] <= z <= b.head[2]), spine[0].name)

    def fin(name: str, root: tuple, tip: tuple) -> Bone:
        r = (root[0] + dx, root[1] + dy, root[2] + dz)
        return Bone(name, r, (tip[0] + dx, tip[1] + dy, tip[2] + dz), host(r[2]))

    bones.append(fin("dorsal", (0.0, *DORSAL_PTS[3]), (0.0, *DORSAL_PTS[7])))
    bones.append(fin("anal", (0.0, *ANAL_PTS[2]), (0.0, *ANAL_PTS[5])))
    for name, pts, rx, out in (("pectoral", PECT_PTS, PECT_ROOT_X, 8.0), ("pelvic", PELVIC_PTS, 6.0, 6.0)):
        tip = min(pts, key=lambda q: q[0])
        for side, tag in ((1, "l"), (-1, "r")):
            tx, tz = side * (rx + out), tip[1]
            if name == "pectoral":
                tx, tz = _toe(tx, tz, side, rx)
            bones.append(fin(f"{name}_{tag}", (side * rx, *pts[0]), (tx, tip[0], tz)))
    return Skeleton(bones)


def solids() -> tuple[list[Solid], Skeleton, list[Solid]]:
    spine = [f"spine{i}" for i in range(SPINE_BONES)]
    along, tail_chain = Chain(spine + ["tail"]), Chain([spine[-1], "tail"])
    parts: list = [(bd.Solid.make_loft([_ring(*s) for s in SECTIONS], ruled=True), "angelfish_body", along)]
    for z0, z1 in BANDS:
        parts.append((_band(z0, z1, BLUE_PUSH), "angelfish_band", along))
    parts += [(p, r, tail_chain) for p, r in _fin_layers(TAIL_PTS)]
    parts += [(p, r, Rigid("dorsal")) for p, r in _fin_layers(DORSAL_PTS)]
    parts += [(p, r, Rigid("anal")) for p, r in _fin_layers(ANAL_PTS)]
    for name, pts, rx, lean in (("pectoral", PECT_PTS, PECT_ROOT_X, 14.0), ("pelvic", PELVIC_PTS, 6.0, 8.0)):
        for tag, pair in zip("lr", _paired(pts, rx, lean)):
            if name == "pectoral":
                side = 1 if tag == "l" else -1
                pair = [(at(at(at(p, x=-side * rx, z=-PECT_ROOT_Z), ry=-side * PECT_TOE_DEG), x=side * rx, z=PECT_ROOT_Z), r) for p, r in pair]
            parts += [(p, r, Rigid(f"{name}_{tag}")) for p, r in pair]
    hh, hw = _lerp_section(104.0)
    for side in (1, -1):
        parts.append((at(bd.Sphere(11.0), x=side * (hw - 2.0), y=12.0, z=104.0), "angelfish_eye", Rigid("spine0")))
        parts.append((at(bd.Sphere(6.5), x=side * (hw + 6.0), y=12.0, z=106.0), "trim_black", Rigid("spine0")))
    parts.append((at(bd.Sphere(3.5), y=-3.0, z=126.0), "trim_black", Rigid("spine0")))   # the small mouth
    # centre the whole fish on the origin
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    d = [-(lo[i] + hi[i]) / 2 for i in range(3)]
    parts = [(at(p, x=d[0], y=d[1], z=d[2]), r, b) for p, r, b in parts]
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    length = hi[2] - lo[2]
    expect(285.0 <= length <= 315.0, f"angelfish {length:.0f} mm long; the brief says about 300")
    expect(all(abs(lo[i] + hi[i]) < 1.0 for i in range(3)), f"angelfish bounds {lo}..{hi} are not centred on the origin")
    expect(length > hi[1] - lo[1] and length > hi[0] - lo[0], "the longest side is Z, nose to tail")
    body = bbox_mm(parts[0][0])
    expect(body[1][2] > 0 > body[0][2] and body[1][2] - hi[2] > -0.01, "the body's nose is the +Z end")
    expect(hi[0] - lo[0] < 0.3 * length, "a flat fish: thin across X")
    expect(sum(1 for _, r, _ in parts if r in ("angelfish_band", "angelfish_fin_blue")) >= len(BANDS) + 3, "five blue bands and blue fin edges")
    _, hw_root = _lerp_section(PECT_ROOT_Z)
    expect(PECT_ROOT_X - (FIN_T + 1.0) / 2 >= hw_root, f"the pectoral's inner face ({PECT_ROOT_X - (FIN_T + 1.0) / 2:.1f} mm) is inside the "
           f"body ({hw_root:.1f} mm half-wide at its root); the swim would clip it")
    skel = _skeleton(0.0, d[1], d[2])
    expect(skel.names()[:SPINE_BONES] == spine and skel.bone("tail").parent == spine[-1], "the tail bone is the last spine child")
    expect(abs(skel.bone("tail").tail[2] - lo[2]) < 3.0, "the tail bone ends at the tail fin's tip")
    expect(skel.bone("dorsal").parent not in ("spine0", "tail"), "the dorsal fin roots on the mid-body spine")
    expect(skel.bone("anal").parent not in ("spine0", "tail"), "the anal fin roots on the mid-body spine")
    return ([Solid(p, r, b, shading="smooth") for p, r, b in parts], skel, [Solid(p, r, shading="smooth") for p, r, _ in parts])


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    bound, skel, static = solids()
    expect_bone_count(skel, SLUG)
    rep = export_solids_glb(bound, d / f"{SLUG}.glb", "Angelfish", skeleton=skel, smooth_tol_mm=0.1, smooth_ang=0.4)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static, smooth_tol_mm=0.1, smooth_ang=0.4)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("Angelfish")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Smooth-shaded angelfish, about 30 cm: a tall flat yellow disc body with blue bands, swept-back "
                   "blue-edged dorsal and anal fins, forked tail, small pectoral fins, two pelvic filaments, round eye "
                   "and small mouth. Skinned to a 5-bone spine, tail and fin bones. No script.",
        "tags": ["angelfish", "fish", "creature", "organic", "reef", "rigged"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [60, LENGTH],
        "mount": "centred on the origin, Y up, nose toward +Z",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}
