"""clownfish: a smooth-shaded clownfish (organics), rigged (M26.13, concept #1222). No script.

Skeleton: spine0..spine4 from the head (just behind the eye) to the tail root, then `tail` (the fin) as the last spine
child, named as the herring's so `SwimTuning` fits; `dorsal`, `pectoral_l/r` and `pelvic_l/r` are rigid fins parented to
the spine bone they root on. The body and bands are weighted along the spine, the tail fin along spine4 and `tail`; the
head, eyes and fins are rigid. The look and triangle count at rest are those of the static fish.

Brief: about 10 cm nose to tail, centred on the origin, Y up, nose toward +Z. A small rounded orange body, three white
bands edged in black (behind the eye, mid-body, tail root) and rounded fins (dorsal, tail, pectoral, pelvic) each with a
white rim and a black edge inside it. Palette roles only: `clownfish_*` roles (scales family on the body, shared swatches)
and `trim_black`. All solids are smooth-shaded.

Bands are thin lofts of the body's own sections, pushed out a little: black (a touch wider than the white) under white,
so the white shows with a black edge each side. Fins are three stacked plates (white rim, black, orange), each smaller
and a little thicker than the one under it.
"""
import math

import build123d as bd

import numpy as np

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count

SLUG, GROUP = "clownfish", "organics"
USES: list[str] = []
LENGTH = 100.0
MAX_TRIANGLES = 8000
SPINE_BONES = 5
HEAD_Z, TAIL_ROOT_Z, TAIL_END_Z = 44.0, -26.0, -51.0     # spine runs head to tail root (pre-centring z); the tail bone to the fin's end
MAX_BIND_MM = 60.0
# (z, half height, half width), nose to tail root (mm, before centring)
SECTIONS = [(50.0, 1.5, 1.5), (48.0, 8.0, 6.5), (42.0, 14.0, 9.5), (30.0, 19.0, 11.5), (15.0, 21.5, 12.0),
            (0.0, 20.5, 11.5), (-12.0, 15.5, 8.5), (-22.0, 8.5, 5.0), (-26.0, 7.5, 4.5)]
RING = 16
# white bands (z from, z to), nose to tail; the black edge adds BLACK_EDGE_MM each side
BANDS = [(23.0, 34.0), (-7.0, 7.0), (-24.0, -18.0)]
BLACK_EDGE_MM = 1.6
WHITE_PUSH, BLACK_PUSH = 1.3, 0.5                # how far each band stands off the body's surface
FIN_T = 1.4
# fin outlines (y, z), closed; rounded by Chaikin cutting
TAIL_PTS = [(6, -22), (11, -30), (15, -40), (13.5, -48), (7, -51), (-7, -51), (-13.5, -48), (-15, -40), (-11, -30), (-6, -22)]
DORSAL_PTS = [(16, 24), (25, 19), (30, 12), (31, 4), (29, -3), (27, -10), (24, -16), (16, -21), (12, -12), (12, 10)]
PECT_PTS = [(-3, 24), (-8, 22), (-14, 16), (-15, 9), (-11, 8), (-6, 13)]
PELVIC_OLD_PTS = [(-15, 20), (-25, 14), (-28, 6), (-24, 5), (-17, 10), (-14, 12)]
PELVIC_AREA, PELVIC_SHIFT_Z = 0.6, -25.0         # outline area kept (about the root), and the move back (25% of body length)


def _pelvic_pts() -> list[tuple[float, float]]:
    k = math.sqrt(PELVIC_AREA)
    ry, rz = PELVIC_OLD_PTS[0]
    return [(ry + (y - ry) * k, rz + (z - rz) * k + PELVIC_SHIFT_Z) for y, z in PELVIC_OLD_PTS]


PELVIC_PTS = _pelvic_pts()


def _lerp_section(z: float) -> tuple[float, float]:
    for (z0, h0, w0), (z1, h1, w1) in zip(SECTIONS, SECTIONS[1:]):
        if z1 <= z <= z0:
            t = (z0 - z) / (z0 - z1)
            return h0 + (h1 - h0) * t, w0 + (w1 - w0) * t
    raise ValueError(f"z {z} is outside the body")


def _ring(z: float, hh: float, hw: float) -> bd.Wire:
    pts = [bd.Vector(hw * math.cos(2 * math.pi * k / RING), hh * math.sin(2 * math.pi * k / RING), z) for k in range(RING)]
    return bd.Wire.make_polygon(pts, close=True)


def _loft(zs: list[float], push: float) -> bd.Shape:
    return bd.Solid.make_loft([_ring(z, *(v + push for v in _lerp_section(z))) for z in zs], ruled=True)


def _band(z_from: float, z_to: float, push: float) -> bd.Shape:
    """Samples every ~4 mm and at each body section inside the range, so the band never cuts a corner of the body."""
    n = max(2, int(abs(z_from - z_to) / 4.0) + 1)
    zs = {z_from + (z_to - z_from) * i / (n - 1) for i in range(n)}
    zs |= {z for z, _, _ in SECTIONS if min(z_from, z_to) < z < max(z_from, z_to)}
    return _loft(sorted(zs, reverse=True), push)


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


def _fin_layers(pts: list[tuple[float, float]]) -> list[tuple[bd.Shape, str]]:
    """White rim, then black, then orange, each smaller about the outline's centre and a little thicker."""
    pts = _chaikin(pts)
    cy = sum(p[0] for p in pts) / len(pts)
    cz = sum(p[1] for p in pts) / len(pts)
    out = []
    for scale, role, thick in ((1.0, "clownfish_fin_white", FIN_T), (0.93, "clownfish_fin_black", FIN_T + 0.5), (0.85, "clownfish_fin_orange", FIN_T + 1.0)):
        out.append((_plate([(cy + (y - cy) * scale, cz + (z - cz) * scale) for y, z in pts], thick), role))
    return out


def _paired(pts: list[tuple[float, float]], root_x: float, lean: float) -> list[list[tuple[bd.Shape, str]]]:
    """A fin on each side: its root at (root_x, pts[0].y), leaning outward by `lean` degrees about Z."""
    y0 = pts[0][0]
    sides = []
    for side in (1, -1):
        sides.append([(at(at(at(s, y=-y0), rz=side * lean), x=side * root_x, y=y0), r) for s, r in _fin_layers(pts)])
    return sides


def _skeleton(dx: float, dy: float, dz: float) -> Skeleton:
    """The clownfish's bones in the final (centred) frame."""
    spine = lay_chain("spine", [(0.0, dy, HEAD_Z + dz), (0.0, dy, TAIL_ROOT_Z + dz)], SPINE_BONES)
    bones = spine + [Bone("tail", spine[-1].tail, (0.0, dy, TAIL_END_Z + dz), spine[-1].name)]

    def host(z: float) -> str:
        return next((b.name for b in spine if b.tail[2] <= z <= b.head[2]), spine[0].name)

    def fin(name: str, root: tuple, tip: tuple) -> Bone:
        r = (root[0] + dx, root[1] + dy, root[2] + dz)
        return Bone(name, r, (tip[0] + dx, tip[1] + dy, tip[2] + dz), host(r[2]))

    bones.append(fin("dorsal", (0.0, *DORSAL_PTS[0]), (0.0, *DORSAL_PTS[2])))
    for name, pts, rx in (("pectoral", PECT_PTS, 8.0), ("pelvic", PELVIC_PTS, 4.0)):
        tip = min(pts, key=lambda q: q[0])
        for side, tag in ((1, "l"), (-1, "r")):
            bones.append(fin(f"{name}_{tag}", (side * rx, *pts[0]), (side * (rx + 6.0), *tip)))
    return Skeleton(bones)


def solids() -> tuple[list[Solid], Skeleton, list[Solid]]:
    spine = [f"spine{i}" for i in range(SPINE_BONES)]
    along, tail_chain = Chain(spine + ["tail"]), Chain([spine[-1], "tail"])
    parts: list = [(bd.Solid.make_loft([_ring(*s[:1], *s[1:]) for s in SECTIONS], ruled=True), "clownfish_body", along)]
    for z0, z1 in BANDS:
        parts.append((_band(z0 - BLACK_EDGE_MM, z1 + BLACK_EDGE_MM, BLACK_PUSH), "clownfish_band_edge", along))
        parts.append((_band(z0, z1, WHITE_PUSH), "clownfish_band_white", along))
    parts += [(p, r, tail_chain) for p, r in _fin_layers(TAIL_PTS)]
    parts += [(p, r, Rigid("dorsal")) for p, r in _fin_layers(DORSAL_PTS)]
    for name, pts, rx, lean in (("pectoral", PECT_PTS, 8.0, 12.0), ("pelvic", PELVIC_PTS, 4.0, 25.0)):
        for tag, pair in zip("lr", _paired(pts, rx, lean)):
            parts += [(p, r, Rigid(f"{name}_{tag}")) for p, r in pair]
    hh, hw = _lerp_section(38.0)
    for side in (1, -1):
        parts.append((at(bd.Sphere(2.8), x=side * hw * 0.88, y=5.0, z=38.0), "trim_black", Rigid("spine0")))
    # centre the whole fish on the origin
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    d = [-(lo[i] + hi[i]) / 2 for i in range(3)]
    parts = [(at(p, x=d[0], y=d[1], z=d[2]), r, b) for p, r, b in parts]
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    length = hi[2] - lo[2]
    expect(95.0 <= length <= 105.0, f"clownfish {length:.0f} mm long; the brief says about 100")
    expect(all(abs(lo[i] + hi[i]) < 1.0 for i in range(3)), f"clownfish bounds {lo}..{hi} are not centred on the origin")
    expect(length > hi[1] - lo[1] and length > hi[0] - lo[0], "the longest side is Z, nose to tail")
    body = bbox_mm(parts[0][0])
    expect(body[1][2] > 0 > body[0][2] and body[1][2] - hi[2] > -0.01, "the body's nose is the +Z end")
    expect(sum(1 for _, r, _ in parts if r in ("clownfish_band_white", "clownfish_fin_white")) >= 3 + 1, "three white bands and white fin rims")
    skel = _skeleton(*d)
    expect(skel.names()[:SPINE_BONES] == spine and skel.bone("tail").parent == spine[-1], "the tail bone is the last spine child")
    expect(abs(skel.bone("tail").tail[2] - lo[2]) < 1.0, "the tail bone ends at the tail fin's end")
    def area(pts: list[tuple[float, float]]) -> float:
        return abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1]))) / 2

    expect(abs(area(PELVIC_PTS) / area(PELVIC_OLD_PTS) - 0.6) < 0.03, "the pelvic outline is about 60% of its old area")
    expect(abs(PELVIC_PTS[0][1] - PELVIC_OLD_PTS[0][1] - PELVIC_SHIFT_Z) < 1e-6 and abs(PELVIC_SHIFT_Z) / LENGTH == 0.25,
           "the pelvic root is 25% of body length further back")
    bh, bw = _lerp_section(PELVIC_PTS[0][1])
    expect((4.0 / bw) ** 2 + (PELVIC_PTS[0][0] / bh) ** 2 < 0.9, "the pelvic root sits inside the body's silhouette")
    expect(min(q[1] for q in PELVIC_PTS) >= TAIL_ROOT_Z - 1.0, "the pelvic fin stays forward of the tail root")
    for tag in "lr":
        pb = skel.bone(f"pelvic_{tag}")
        hb = skel.bone(pb.parent)
        expect(hb.name.startswith("spine") and hb.tail[2] <= pb.head[2] <= hb.head[2],
               f"pelvic_{tag} is parented to the spine bone containing its root z")
    expect(skel.bone("dorsal").parent not in ("spine0", "tail"), "the dorsal fin roots on the mid-body spine")
    return ([Solid(p, r, b, shading="smooth") for p, r, b in parts], skel, [Solid(p, r, shading="smooth") for p, r, _ in parts])


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    bound, skel, static = solids()
    expect_bone_count(skel, SLUG)
    rep = export_solids_glb(bound, d / f"{SLUG}.glb", "Clownfish", skeleton=skel, smooth_tol_mm=0.1, smooth_ang=0.4)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static, smooth_tol_mm=0.1, smooth_ang=0.4)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("Clownfish")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Smooth-shaded clownfish, about 10 cm: rounded orange body, three white bands edged in black, "
                   "rounded dorsal, tail, pectoral and pelvic fins with a white rim and black edge. Skinned to a 5-bone spine, "
                   "tail and fin bones. No script.",
        "tags": ["clownfish", "fish", "creature", "organic", "reef", "rigged"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [60, LENGTH],
        "mount": "centred on the origin, Y up, nose toward +Z",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}
