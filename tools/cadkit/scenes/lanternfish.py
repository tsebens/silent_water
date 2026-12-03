"""lanternfish: a smooth-shaded lanternfish (organics), rigged (M27.27, concept #1251). No script, no behaviour.

Skeleton: spine0..spine4 from the head's rear edge (z 24, where the head is one rigid piece with the eyes) to the tail
root, then `tail` as the last spine child; `dorsal`, `pectoral_l/r` rigid fins on the spine bone they root on (named as
the herring's, so `SwimTuning` fits). The body, its light spots and the adipose and anal fins are weighted along the
spine, the tail fin to `tail` blended with spine4. Look and triangle count at rest are those of the static fish.

Brief: about 8 cm nose to tail, centred on the origin, Y up, nose toward +Z. A slender dark silver-black body, a blunt
head with very large eyes, rows of small pale blue light spots (photophores) along the belly and flanks, a forked tail
and small fins. Palette roles only (M28.12), one set per asset over shared swatches: `lanternfish_body` (scales, tail-ward; silver belly
countershaded to a slate back), `lanternfish_fin`, `lanternfish_eye`, `lanternfish_pupil` and `lanternfish_photophore` (spotted
glow, glows `light_photophore`).
"""
import math

import numpy as np
import build123d as bd

from cadkit.solids import Solid, at, prism, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count

SLUG, GROUP = "lanternfish", "organics"
USES: list[str] = []
LENGTH = 80.0
MAX_TRIANGLES = 8000
STATIC_TRIANGLES = 3748                         # the unrigged lanternfish, unchanged by the rig
HEAD_Z, TAIL_Z = 24.0, -42.0                    # pre-centring: the spine starts at the head's rear edge; the tail fin ends at -42
SPINE_BONES = 5
MAX_BIND_MM = 30.0
# (z, half height, half width), nose to tail root (mm, before centring)
SECTIONS = [(40.0, 1.5, 1.5), (38.0, 5.0, 4.0), (32.0, 9.0, 6.0), (24.0, 11.0, 7.0), (10.0, 11.0, 6.5),
            (-6.0, 9.0, 5.0), (-20.0, 6.5, 3.8), (-30.0, 4.0, 2.5), (-36.0, 3.0, 2.0)]
RING = 16
FIN_T = 0.7
TAIL_PTS = [(2.5, -32), (6, -35), (10, -38), (15, -42), (9, -40), (4, -37), (0, -36),
            (-4, -37), (-9, -40), (-15, -42), (-10, -38), (-6, -35), (-2.5, -32)]       # (y, z)
DORSAL_PTS = [(9, 8), (17, 3), (19, -2), (9, -9)]
ADIPOSE_PTS = [(5, -24), (8, -28), (4, -31)]
PECT_PTS = [(-1, 20), (-4, 14), (-9, 8), (-8, 15), (-4, 22)]
ANAL_PTS = [(-6, -10), (-12, -18), (-12, -24), (-5, -24)]


def _lerp_section(z: float) -> tuple[float, float]:
    for (z0, h0, w0), (z1, h1, w1) in zip(SECTIONS, SECTIONS[1:]):
        if z1 <= z <= z0:
            t = (z0 - z) / (z0 - z1)
            return h0 + (h1 - h0) * t, w0 + (w1 - w0) * t
    raise ValueError(f"z {z} is outside the body")


def _ring(z: float, hh: float, hw: float) -> bd.Wire:
    pts = [bd.Vector(hw * math.cos(2 * math.pi * k / RING), hh * math.sin(2 * math.pi * k / RING), z) for k in range(RING)]
    return bd.Wire.make_polygon(pts, close=True)


def _plate(pts: list[tuple[float, float]], thick: float = FIN_T) -> bd.Shape:
    """A plate in the YZ plane from (y, z) points, `thick` about X=0."""
    face = bd.Face(bd.Wire.make_polygon([bd.Vector(0, y, z) for y, z in pts], close=True))
    return at(bd.extrude(face, amount=thick, dir=(1, 0, 0)), x=-thick / 2)


def _spot(z: float, ang_deg: float, side: int, r: float = 0.75) -> bd.Shape:
    """A light spot on the body surface at angle `ang_deg` below the horizontal (the section's ellipse), on `side`."""
    hh, hw = _lerp_section(z)
    a = math.radians(ang_deg)
    return at(prism(6, r, 0.8), x=side * (hw * 0.97) * math.cos(a), y=-(hh * 0.97) * math.sin(a), z=z, ry=90 * side)


def _skeleton(dx: float, dy: float, dz: float) -> Skeleton:
    """The lanternfish's bones in the final (centred) frame."""
    spine = lay_chain("spine", [(0.0, dy, HEAD_Z + dz), (0.0, dy, -36.0 + dz)], SPINE_BONES)
    last = spine[-1]
    bones = spine + [Bone("tail", last.tail, (0.0, last.tail[1], TAIL_Z + dz), last.name)]

    def host(z: float) -> str:
        return next((b.name for b in spine if b.tail[2] <= z <= b.head[2]), spine[0].name)

    def fin(name: str, root: tuple, tip: tuple) -> Bone:
        r = (root[0] + dx, root[1] + dy, root[2] + dz)
        return Bone(name, r, (tip[0] + dx, tip[1] + dy, tip[2] + dz), host(r[2]))

    bones.append(fin("dorsal", (0.0, DORSAL_PTS[0][0], DORSAL_PTS[0][1]), (0.0, DORSAL_PTS[1][0], DORSAL_PTS[1][1])))
    for side, tag in ((1, "l"), (-1, "r")):
        bones.append(fin(f"pectoral_{tag}", (side * 5.5, 0.0, PECT_PTS[0][1]), (side * 9.0, PECT_PTS[2][0], PECT_PTS[2][1])))
    return Skeleton(bones)


def solids() -> tuple[list[Solid], Skeleton, list[Solid]]:
    body = bd.Solid.make_loft([_ring(*s) for s in SECTIONS], ruled=True)
    spine = [f"spine{i}" for i in range(SPINE_BONES)]
    along = Chain(spine + ["tail"])
    parts: list = [(body, "lanternfish_body", along), (_plate(TAIL_PTS, FIN_T), "lanternfish_fin", Chain([spine[-1], "tail"])),
                   (_plate(DORSAL_PTS), "lanternfish_fin", Rigid("dorsal")),
                   (_plate(ADIPOSE_PTS, 0.5), "lanternfish_fin", Rigid("spine3")), (_plate(ANAL_PTS), "lanternfish_fin", Rigid("spine2"))]
    for s, tag in ((1, "l"), (-1, "r")):
        pect = at(at(at(_plate(PECT_PTS, 0.5), y=1.0), rz=-s * 25.0), x=s * 5.5, y=-1.0)
        parts.append((pect, "lanternfish_fin", Rigid(f"pectoral_{tag}")))
    n0 = len(parts)
    # very large eyes on the blunt head
    for s in (1, -1):
        hh, hw = _lerp_section(30.0)
        parts.append((at(bd.Sphere(4.3), x=s * hw * 0.78, y=hh * 0.1, z=30.0), "lanternfish_eye", Rigid("spine0")))
        parts.append((at(bd.Sphere(2.6), x=s * (hw * 0.78 + 3.1), y=hh * 0.1 + 0.2, z=30.0 + 1.6), "lanternfish_pupil", Rigid("spine0")))
    # light spots: a belly row, a lower flank row and a short upper flank row, both sides
    spots = 0
    for s in (1, -1):
        for i in range(12):
            z = 20.0 - 4.2 * i
            parts.append((_spot(z, 62.0, s), "lanternfish_photophore", along))
            parts.append((_spot(z - 2.0, 25.0, s, 0.6), "lanternfish_photophore", along))
            spots += 2
    for i in range(7):
        parts.append((_spot(22.0 - 2.0 * i * 1.0 - 4.0 * i, -8.0, 1, 0.5), "lanternfish_photophore", along))
        parts.append((_spot(22.0 - 6.0 * i, -8.0, -1, 0.5), "lanternfish_photophore", along))
        spots += 2
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    d = [-(lo[i] + hi[i]) / 2 for i in range(3)]
    parts = [(at(p, x=d[0], y=d[1], z=d[2]), r, b) for p, r, b in parts]
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    length = hi[2] - lo[2]
    expect(75.0 <= length <= 85.0, f"lanternfish {length:.0f} mm long; the brief says about 80")
    expect(all(abs(lo[i] + hi[i]) < 1.0 for i in range(3)), f"lanternfish bounds {lo}..{hi} are not centred on the origin")
    expect(length > hi[1] - lo[1] and length > hi[0] - lo[0], "the longest side is Z, nose to tail")
    b = bbox_mm(parts[0][0])
    expect(b[1][2] > 0 > b[0][2] and abs(b[1][2] - hi[2]) < 0.01, "the body's nose is the +Z end and the tail is at -Z")
    tail = bbox_mm(parts[1][0])
    expect(tail[0][2] < b[0][2] - 4.0, "the forked tail stands behind the body, at -Z")
    expect(tail[1][1] - tail[0][1] > 25.0, "the tail is forked: tall at its tips")
    eye = bbox_mm(parts[n0][0])
    expect(eye[1][2] - eye[0][2] > 0.09 * length, "very large eyes: each is at least a ninth of the length across")
    expect(eye[0][2] > 0, "the eyes are on the head, toward +Z")
    expect(spots >= 40, f"only {spots} light spots; the rows should read as rows")
    skel = _skeleton(*d)
    expect(skel.names()[:SPINE_BONES] == spine and skel.bone("tail").parent == spine[-1], "the tail bone is the last spine child")
    expect(abs(skel.bone("tail").tail[2] - lo[2]) < 1.0, "the tail bone ends at the fork's tips")
    expect(skel.bone("dorsal").parent not in ("spine0", "tail"), "the dorsal fin roots on the mid-body spine")
    return ([Solid(p, r, b, shading="smooth") for p, r, b in parts], skel, [Solid(p, r, shading="smooth") for p, r, _ in parts])


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    bound, skel, static = solids()
    expect_bone_count(skel, SLUG)
    rep = export_solids_glb(bound, d / f"{SLUG}.glb", "Lanternfish", skeleton=skel, smooth_tol_mm=0.1, smooth_ang=0.4)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static, smooth_tol_mm=0.1, smooth_ang=0.4)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris == STATIC_TRIANGLES, f"{tris} triangles; the static lanternfish has {STATIC_TRIANGLES}")
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("Lanternfish")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Smooth-shaded lanternfish, about 8 cm: slender dark silver-black body, blunt head with very large "
                   "eyes, rows of small pale blue light spots along belly and flanks, forked tail, small fins. Skinned to a 5-bone spine, tail and fin bones. No script.",
        "tags": ["lanternfish", "fish", "creature", "organic", "deep sea", "bioluminescent"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [30, LENGTH],
        "mount": "centred on the origin, Y up, nose toward +Z",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}
