"""shark: a smooth-shaded grey reef shark (organics), rigged (M26.1 model, M26.2 rig; concept #1217). No script.

Skeleton: `spine0`..`spine4` from the nose to the tail root, then `tail` (the caudal fin) as the last spine child;
`dorsal` (the first dorsal) and `pectoral_l/r` are rigid fins; the second dorsal, pelvic and anal fins ride the spine
bone they root on and the eyes ride `spine0`. The body is weighted along the spine and tail, the tail fin blended
between `spine4` and `tail`. The look and triangle count at rest are those of the static shark.

Brief: about 1.8 m nose to tail, centred on the origin, Y up, nose toward +Z. A torpedo body (grey back, pale belly), a
tall swept first dorsal fin, long pectorals, small second dorsal, pelvic and anal fins, and a crescent tail whose upper
lobe is longer, with a dark trailing edge. Palette roles only (M28.12), one set per asset, smooth skin: `shark_back` (countershaded to silver), `shark_belly`,
`shark_fin` (fins and tail), `shark_tail_edge` and `shark_eye`.

The body is a ruled loft of elliptical rings sampled every ~60 mm from a Catmull-Rom curve through SECTIONS, so the
silhouette is smooth. The belly is the body cut along a line that follows its depth. Fins are plates.
"""
import math

import numpy as np
import build123d as bd

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene

SLUG, GROUP = "shark", "organics"
USES: list[str] = []
LENGTH = 1800.0
MAX_TRIANGLES = 8000
STATIC_TRIANGLES = 2588                         # the unrigged shark, unchanged by the rig
SPINE_BONES = 5
MAX_BIND_MM = 450.0                                # the caudal fin is 410 mm from its bone head (a leaf bone reads back as a point)
# (z, half height, half width), nose to tail root (mm, before centring)
SECTIONS = [(900.0, 4.0, 4.0), (870.0, 28.0, 34.0), (800.0, 58.0, 62.0), (680.0, 92.0, 82.0), (480.0, 122.0, 98.0),
            (250.0, 138.0, 104.0), (0.0, 138.0, 102.0), (-250.0, 118.0, 84.0), (-450.0, 84.0, 60.0),
            (-600.0, 50.0, 36.0), (-690.0, 38.0, 24.0)]
RING = 20
STEP = 60.0
BELLY_LINE = 0.28          # the colour change sits this fraction of the half height below the centre line
FIN_T = 14.0
# fin outlines
TAIL_PTS = [(34, -640), (110, -690), (230, -770), (340, -880), (350, -905), (300, -885), (210, -840), (110, -800),
            (20, -790), (-70, -800), (-140, -845), (-165, -850), (-150, -790), (-95, -715), (-34, -640)]
DORSAL_PTS = [(100, 235), (190, 150), (270, 40), (340, -75), (305, -92), (235, -72), (175, -95), (110, -140)]
DORSAL2_PTS = [(80, -400), (130, -440), (120, -480), (80, -470), (70, -440)]
PECT_PTS = [(0, 390), (110, 330), (260, 150), (330, 40), (300, 40), (210, 80), (110, 110), (0, 90)]      # (x, z), right
PELVIC_PTS = [(0, -100), (70, -160), (90, -215), (60, -215), (0, -170)]                                  # (x, z), right
ANAL_PTS = [(-75, -430), (-135, -480), (-120, -505), (-75, -490), (-60, -460)]                           # (y, z)


def _cr(p0: float, p1: float, p2: float, p3: float, t: float) -> float:
    return 0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3)


def _section(z: float) -> tuple[float, float]:
    """Half height and half width at z, on a Catmull-Rom curve through SECTIONS (nose to tail, z decreasing)."""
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


def _belly_cutter() -> bd.Shape:
    """Everything below the colour line, as a loft of wide rectangles following the body's depth."""
    rings = []
    for z in _zs():
        top = -BELLY_LINE * _section(z)[0]
        pts = [bd.Vector(-1000, top, z), bd.Vector(1000, top, z), bd.Vector(1000, -1000, z), bd.Vector(-1000, -1000, z)]
        rings.append(bd.Wire.make_polygon(pts, close=True))
    return bd.Solid.make_loft(rings, ruled=True)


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


def _verts(shape: bd.Shape) -> np.ndarray:
    return np.array([(v.X, v.Y, v.Z) for v in shape.vertices()])


def _skeleton(parts: list[tuple[bd.Shape, str]], fins: dict[str, bd.Shape], d: list[float]) -> Skeleton:
    """The shark's bones in the final (centred) frame; `fins` maps a fin bone to its placed plate."""
    line = [(0.0, d[1], SECTIONS[0][0] + d[2]), (0.0, d[1], SECTIONS[-1][0] + d[2])]
    spine = lay_chain("spine", line, SPINE_BONES)
    last = spine[-1]
    tail_tip = (0.0, d[1] + 130.0, -890.0 + d[2])
    bones = spine + [Bone("tail", last.tail, tail_tip, last.name)]
    for name, shape in fins.items():
        v = _verts(shape)
        if name == "dorsal":
            root = v[v[:, 1] < v[:, 1].min() + 5].mean(axis=0)
            tip = v[v[:, 1].argmax()]
        else:
            ax = np.abs(v[:, 0])
            root = v[ax < ax.min() + 5].mean(axis=0)
            tip = v[ax.argmax()]
        host = next((b.name for b in spine if b.tail[2] <= root[2] <= b.head[2]), spine[-1].name)
        bones.append(Bone(name, tuple(float(x) for x in root), tuple(float(x) for x in tip), host))
    return Skeleton(bones)


def _host(skel: Skeleton, shape: bd.Shape) -> str:
    z = float(_verts(shape)[:, 2].mean())
    return next((b.name for b in skel.bones[:SPINE_BONES] if b.tail[2] <= z <= b.head[2]), f"spine{SPINE_BONES - 1}")


def solids() -> tuple[list[Solid], Skeleton, list[Solid]]:
    body = _body()
    cut = _belly_cutter()
    parts: list[tuple[bd.Shape, str]] = [(body - cut, "shark_back"), (body & cut, "shark_belly")]
    tail = _plate_yz(TAIL_PTS, FIN_T)
    parts.append((tail, "shark_fin"))
    # dark trailing edge: the part of the tail behind a line, a little thicker
    edge = _plate_yz([(500, -770), (500, -1000), (-300, -1000), (-300, -800)], FIN_T + 4.0)
    parts.append((_plate_yz(TAIL_PTS, FIN_T + 4.0) & edge, "shark_tail_edge"))
    parts.append((_plate_yz(DORSAL_PTS, FIN_T), "shark_fin"))                         # 4: first dorsal
    parts.append((_plate_yz(DORSAL2_PTS, FIN_T * 0.7), "shark_fin"))
    parts.append((_plate_yz(ANAL_PTS, FIN_T * 0.7), "shark_fin"))
    parts += [(p, "shark_fin") for p in _paired(PECT_PTS, (60.0, -85.0, 0.0), 28.0)]  # 7, 8: pectoral left, right
    parts += [(p, "shark_fin") for p in _paired(PELVIC_PTS, (35.0, -112.0, 0.0), 20.0)]
    hh, hw = _section(770.0)
    for side in (1, -1):
        parts.append((at(bd.Sphere(11.0), x=side * hw * 0.93, y=8.0, z=770.0), "shark_eye"))
    # centre the whole shark on the origin
    lo = [min(bbox_mm(p)[0][i] for p, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _ in parts) for i in range(3)]
    d = [-(lo[i] + hi[i]) / 2 for i in range(3)]
    parts = [(at(p, x=d[0], y=d[1], z=d[2]), r) for p, r in parts]
    lo = [min(bbox_mm(p)[0][i] for p, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _ in parts) for i in range(3)]
    length = hi[2] - lo[2]
    expect(1700.0 <= length <= 1900.0, f"shark {length:.0f} mm long; the brief says about 1800")
    expect(all(abs(lo[i] + hi[i]) < 1.0 for i in range(3)), f"shark bounds {lo}..{hi} are not centred on the origin")
    expect(length > hi[1] - lo[1] and length > hi[0] - lo[0], "the longest side is Z, nose to tail")
    nose = bbox_mm(parts[0][0])
    expect(nose[1][2] - hi[2] > -0.01, "the body's nose is the +Z end")
    expect(hi[1] - lo[1] > 0.25 * length and (hi[1] - 0) > (0 - lo[1]), "the dorsal fin and tail make Y up")
    expect(any(r == "shark_tail_edge" for _, r in parts) and any(r == "shark_belly" for _, r in parts), "dark tail edge and pale belly")
    skel = _skeleton(parts, {"dorsal": parts[4][0], "pectoral_l": parts[7][0], "pectoral_r": parts[8][0]}, d)
    expect(skel.names()[:SPINE_BONES] == [f"spine{i}" for i in range(SPINE_BONES)]
           and skel.bone("tail").parent == f"spine{SPINE_BONES - 1}", "the tail bone is the last spine child")
    expect(skel.bone("pectoral_l").tail[0] > 0 > skel.bone("pectoral_r").tail[0], "pectoral_l is the +X fin")
    expect(skel.bone("dorsal").parent not in ("spine0", "tail"), "the first dorsal roots on the mid-body spine")
    along = Chain([f"spine{i}" for i in range(SPINE_BONES)] + ["tail"])
    binds: list = [along, along, Chain([f"spine{SPINE_BONES - 1}", "tail"]), Chain([f"spine{SPINE_BONES - 1}", "tail"]),
                   Rigid("dorsal"), Rigid(_host(skel, parts[5][0])), Rigid(_host(skel, parts[6][0])),
                   Rigid("pectoral_l"), Rigid("pectoral_r")]
    binds += [Rigid(_host(skel, p)) for p, _ in parts[9:11]] + [Rigid("spine0")] * 2
    expect(len(binds) == len(parts), "every part is bound")
    return ([Solid(p, r, b, shading="smooth") for (p, r), b in zip(parts, binds)], skel,
            [Solid(p, r, shading="smooth") for p, r in parts])


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    bound, skel, static = solids()
    expect_bone_count(skel, SLUG)
    rep = export_solids_glb(bound, d / f"{SLUG}.glb", "Shark", skeleton=skel, smooth_tol_mm=0.4, smooth_ang=0.4)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static, smooth_tol_mm=0.4, smooth_ang=0.4)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris == STATIC_TRIANGLES, f"{tris} triangles; the static shark has {STATIC_TRIANGLES}")
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("Shark")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Smooth-shaded grey reef shark, about 1.8 m: torpedo body with grey back and pale belly, tall swept "
                   "first dorsal, long pectorals, crescent tail with a longer upper lobe and a dark trailing edge. "
                   "Skinned to a 5-bone spine, tail, first dorsal and pectoral bones. No script.",
        "tags": ["shark", "fish", "creature", "organic", "reef", "predator", "rigged"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [700, LENGTH],
        "mount": "centred on the origin, Y up, nose toward +Z",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}
