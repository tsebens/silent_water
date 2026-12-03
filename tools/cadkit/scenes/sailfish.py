"""sailfish: a smooth-shaded sailfish about 2.5 m bill tip to tail tip (organics; M26.46, concept #1235). No script. Rigged (M26.47).

Skeleton: `spine0`..`spine5` from the bill tip to the tail root, then `tail` (the fin) as the last spine child, so
`SwimTuning` fits (with six spine names); `dorsal` is the sail's bone and `pectoral_l/r`, `pelvic_l/r` the paired fins',
all parented to the spine bone they root on. The body is weighted along the spine and tail, the tail fin along
`spine5` and `tail`; the sail, the fins and the eyes are rigid. Rest pose and triangle count are those of the static mesh.

Brief: long streamlined body, a long sharp bill, a huge sail-like dorsal fin along most of the back, deeply forked
crescent tail, dark blue back and silver belly. Centred on the origin (bounding box), Y up, nose toward +Z. Palette
roles only (M28.12), one set per asset: `sailfish_back` and `sailfish_belly` (scales, tail-ward; the back fades to silver),
`sailfish_sail` (the sail, tail and pectoral fins), `sailfish_fin` (the small anal, second dorsal and pelvic fins) and `sailfish_eye`.

The body and bill are one ruled loft of elliptical rings (narrow side to side) sampled every ~60 mm from a Catmull-Rom
curve through SECTIONS, so the silhouette is smooth. The belly is the body, behind the head, cut along a line that
follows its depth. Fins are plates.
"""
import math

import build123d as bd

import numpy as np

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count

SLUG, GROUP = "sailfish", "organics"
USES: list[str] = []
LENGTH = 2500.0
MAX_TRIANGLES = 8000
SPINE_BONES = 6
HEAD_Z, TAIL_ROOT_Z, TAIL_END_Z = 1250.0, -900.0, -1250.0   # pre-centring z: spine bill tip to tail root; tail bone to the fin's end
MAX_BIND_MM = 700.0
PECT_ROOT, PELVIC_ROOT = (55.0, -85.0), (22.0, -125.0)     # (x, y) of each paired fin's root
# (z, half height, half width), bill tip to tail root (mm, before centring)
SECTIONS = [(1250.0, 2.0, 2.0), (1100.0, 6.0, 6.0), (950.0, 11.0, 11.0), (820.0, 17.0, 17.0), (760.0, 45.0, 36.0),
            (640.0, 95.0, 62.0), (440.0, 128.0, 74.0), (200.0, 140.0, 76.0), (-50.0, 130.0, 70.0),
            (-300.0, 105.0, 52.0), (-550.0, 70.0, 34.0), (-780.0, 42.0, 20.0), (-900.0, 34.0, 14.0)]
RING = 16
STEP = 60.0
BELLY_LINE = 0.25
CUT_FROM = 780.0           # the belly colour starts behind the bill
FIN_T = 10.0
TAIL_PTS = [(20, -880), (95, -950), (190, -1080), (250, -1250), (212, -1215), (120, -1150), (0, -1115),
            (-120, -1150), (-212, -1215), (-250, -1250), (-190, -1080), (-95, -950), (-20, -880)]
SAIL_PTS = [(85, 560), (230, 520), (390, 420), (470, 300), (450, 130), (410, -50), (340, -230), (260, -360),
            (160, -440), (45, -450)]
SAIL2_PTS = [(40, -640), (100, -700), (110, -730), (30, -745)]
ANAL_PTS = [(-30, -600), (-110, -690), (-100, -725), (-28, -715)]
PECT_PTS = [(0, 560), (110, 450), (260, 220), (300, 130), (250, 170), (130, 330), (0, 380)]       # (x, z), right
PELVIC_PTS = [(0, 330), (50, 160), (70, 20), (50, 60), (0, 230)]                                    # (x, z), right


def _cr(p0: float, p1: float, p2: float, p3: float, t: float) -> float:
    return 0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3)


def _section(z: float) -> tuple[float, float]:
    """Half height and half width at z, on a Catmull-Rom curve through SECTIONS (bill to tail, z decreasing)."""
    s = SECTIONS
    for i in range(len(s) - 1):
        if s[i + 1][0] <= z <= s[i][0]:
            a, b = s[max(i - 1, 0)], s[min(i + 2, len(s) - 1)]
            t = (s[i][0] - z) / (s[i][0] - s[i + 1][0])
            hh = _cr(a[1], s[i][1], s[i + 1][1], b[1], t)
            hw = _cr(a[2], s[i][2], s[i + 1][2], b[2], t)
            return max(hh, 1.0), max(hw, 1.0)
    raise ValueError(f"z {z} is outside the body")


def _zs() -> list[float]:
    n = int((SECTIONS[0][0] - SECTIONS[-1][0]) / STEP)
    top, bot = SECTIONS[0][0], SECTIONS[-1][0]
    return [top + (bot - top) * i / n for i in range(n + 1)]


def _ring(z: float, hh: float, hw: float) -> bd.Wire:
    pts = [bd.Vector(hw * math.cos(2 * math.pi * k / RING), hh * math.sin(2 * math.pi * k / RING), z) for k in range(RING)]
    return bd.Wire.make_polygon(pts, close=True)


def _body() -> bd.Shape:
    return bd.Solid.make_loft([_ring(z, *_section(z)) for z in _zs()], ruled=True)


def _plate_yz(pts: list[tuple[float, float]], thick: float) -> bd.Shape:
    """A plate in the YZ plane from (y, z) points, `thick` about X=0."""
    face = bd.Face(bd.Wire.make_polygon([bd.Vector(0, y, z) for y, z in pts], close=True))
    return at(bd.extrude(face, amount=thick, dir=(1, 0, 0)), x=-thick / 2)


def _plate_xz(pts: list[tuple[float, float]], thick: float) -> bd.Shape:
    """A plate in the XZ plane from (x, z) points, `thick` about Y=0."""
    face = bd.Face(bd.Wire.make_polygon([bd.Vector(x, 0, z) for x, z in pts], close=True))
    return at(bd.extrude(face, amount=thick, dir=(0, 1, 0)), y=-thick / 2)


def _paired(pts: list[tuple[float, float]], root: tuple[float, float, float], droop: float) -> list[bd.Shape]:
    """A horizontal fin on each side, root at `root` = (x, y, z), hanging down by `droop` degrees."""
    out = []
    for side in (1, -1):
        p = _plate_xz([(side * x, z) for x, z in pts], FIN_T)
        out.append(at(at(p, rz=-side * droop), x=side * root[0], y=root[1], z=0.0))
    return out


def _belly_cutter() -> bd.Shape:
    """Everything below the colour line behind the head, as a loft of wide rectangles following the body's depth."""
    rings = []
    zs = [z for z in _zs() if z <= CUT_FROM]
    for z in zs:
        top = -BELLY_LINE * _section(z)[0]
        pts = [bd.Vector(-1000, top, z), bd.Vector(1000, top, z), bd.Vector(1000, -1000, z), bd.Vector(-1000, -1000, z)]
        rings.append(bd.Wire.make_polygon(pts, close=True))
    return bd.Solid.make_loft(rings, ruled=True)


def _skeleton(dx: float, dy: float, dz: float) -> Skeleton:
    """The sailfish's bones in the final (centred) frame."""
    spine = lay_chain("spine", [(0.0, dy, HEAD_Z + dz), (0.0, dy, TAIL_ROOT_Z + dz)], SPINE_BONES)
    bones = spine + [Bone("tail", spine[-1].tail, (0.0, dy, TAIL_END_Z + dz), spine[-1].name)]

    def host(z: float) -> str:
        return next((b.name for b in spine if b.tail[2] <= z <= b.head[2]), spine[-1].name)

    def fin(name: str, root: tuple, tip: tuple) -> Bone:
        r = (root[0] + dx, root[1] + dy, root[2] + dz)
        return Bone(name, r, (tip[0] + dx, tip[1] + dy, tip[2] + dz), host(r[2]))

    bones.append(fin("dorsal", (0.0, 250.0, 50.0), (0.0, SAIL_PTS[4][0], SAIL_PTS[4][1])))   # head mid-sail, so no sail vertex is far from it
    for name, root, z0, reach, droop in (("pectoral", PECT_ROOT, 560.0, (246.0, 130.0), 35.0),
                                         ("pelvic", PELVIC_ROOT, 330.0, (70.0, 20.0), 20.0)):
        tip_x = root[0] + reach[0] if name == "pectoral" else root[0] + 70.0 * math.cos(math.radians(droop))
        tip_y = root[1] - (reach[0] if name == "pectoral" else 70.0) * math.tan(math.radians(droop))
        for side, tag in ((1, "l"), (-1, "r")):
            bones.append(fin(f"{name}_{tag}", (side * root[0], root[1], z0), (side * tip_x, tip_y, reach[1])))
    return Skeleton(bones)


def solids() -> tuple[list[Solid], Skeleton, list[Solid]]:
    spine = [f"spine{i}" for i in range(SPINE_BONES)]
    along, tail_chain = Chain(spine + ["tail"]), Chain([spine[-1], "tail"])
    body = _body()
    cut = _belly_cutter()
    parts: list = [(body - cut, "sailfish_back", along), (body & cut, "sailfish_belly", along)]
    parts.append((_plate_yz(TAIL_PTS, FIN_T), "sailfish_sail", tail_chain))
    parts.append((_plate_yz(SAIL_PTS, FIN_T), "sailfish_sail", Rigid("dorsal")))      # 3: the sail
    parts.append((_plate_yz(SAIL2_PTS, FIN_T * 0.7), "sailfish_fin", None))
    parts.append((_plate_yz(ANAL_PTS, FIN_T * 0.7), "sailfish_fin", None))
    for name, pts, root, droop, role in (("pectoral", PECT_PTS, (55.0, -85.0, 0.0), 35.0, "sailfish_sail"),
                                         ("pelvic", PELVIC_PTS, (22.0, -125.0, 0.0), 20.0, "sailfish_fin")):
        for tag, p in zip("lr", _paired(pts, root, droop)):
            parts.append((p, role, Rigid(f"{name}_{tag}")))
    hh, hw = _section(730.0)
    for side in (1, -1):
        parts.append((at(bd.Sphere(15.0), x=side * hw * 0.95, y=10.0, z=730.0), "sailfish_eye", None))
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    d = [-(lo[i] + hi[i]) / 2 for i in range(3)]
    parts = [(at(p, x=d[0], y=d[1], z=d[2]), r, b) for p, r, b in parts]
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    skel = _skeleton(*d)
    # the small fins sit on the spine bone under them, the eyes on the head
    def host(p: bd.Shape) -> str:
        z = (bbox_mm(p)[0][2] + bbox_mm(p)[1][2]) / 2
        return next((n for n in spine if skel.bone(n).tail[2] <= z <= skel.bone(n).head[2]), spine[-1])
    parts = [(p, r, Rigid(host(p)) if b is None else b) for p, r, b in parts]
    length = hi[2] - lo[2]
    expect(0.95 * LENGTH <= length <= 1.05 * LENGTH, f"sailfish {length:.0f} mm long; the brief says about {LENGTH:.0f}")
    expect(all(abs(lo[i] + hi[i]) < 1.0 for i in range(3)), f"sailfish bounds {lo}..{hi} are not centred on the origin")
    expect(length > 2 * (hi[1] - lo[1]) and length > hi[0] - lo[0], "the longest side is Z, bill to tail")
    nose = bbox_mm(parts[0][0])
    expect(nose[1][2] - hi[2] > -0.01, "the bill tip is the +Z end")
    sail = bbox_mm(parts[3][0])
    expect(sail[1][1] >= hi[1] - 0.01, "the sail is the top of the fish: Y up")
    expect(sail[1][2] - sail[0][2] > 0.3 * length, "the sail runs along most of the back")
    expect(any(r == "sailfish_belly" for _, r, _ in parts) and sum(r == "sailfish_eye" for _, r, _ in parts) == 2, "silver belly, two eyes")
    expect(skel.names()[:SPINE_BONES] == spine and skel.bone("tail").parent == spine[-1], "the tail bone is the last spine child")
    expect(abs(skel.bone("tail").tail[2] - lo[2]) < 1.0, "the tail bone ends at the tail fin's end")
    expect(skel.bone("pectoral_l").head[0] > 0 > skel.bone("pectoral_r").head[0], "the _l fins are on the +X side")
    expect(skel.bone("dorsal").parent not in ("spine0", "tail"), "the sail roots on the mid-body spine")
    return ([Solid(p, r, b, shading="smooth") for p, r, b in parts], skel, [Solid(p, r, shading="smooth") for p, r, _ in parts])


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    bound, skel, static = solids()
    expect_bone_count(skel, SLUG)
    rep = export_solids_glb(bound, d / f"{SLUG}.glb", "Sailfish", skeleton=skel, smooth_tol_mm=0.4, smooth_ang=0.4)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static, smooth_tol_mm=0.4, smooth_ang=0.4)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("Sailfish")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Smooth-shaded sailfish, about 2.5 m bill to tail: long streamlined body, long sharp bill, huge "
                   "sail-like dorsal fin along the back, deeply forked crescent tail, dark blue back and silver belly. "
                   "Skinned to a 6-bone spine, a tail bone, a sail bone and a bone per pectoral and pelvic fin. No script.",
        "tags": ["sailfish", "fish", "creature", "organic", "open-water", "predator", "rigged"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [900, LENGTH],
        "mount": "centred on the origin, Y up, nose toward +Z",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}
