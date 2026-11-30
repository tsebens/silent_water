"""shark: a smooth-shaded grey reef shark (organics), static (M26.1, concept #1217). No rig, no script.

Brief: about 1.8 m nose to tail, centred on the origin, Y up, nose toward +Z. A torpedo body (grey back, pale belly), a
tall swept first dorsal fin, long pectorals, small second dorsal, pelvic and anal fins, and a crescent tail whose upper
lobe is longer, with a dark trailing edge. Palette roles only, all existing: `fish_back` (back),
`fish_flank` (belly), `fish_fin` (fins and tail), `trim_black` (tail edge, eye). No new swatch.

The body is a ruled loft of elliptical rings sampled every ~60 mm from a Catmull-Rom curve through SECTIONS, so the
silhouette is smooth. The belly is the body cut along a line that follows its depth. Fins are plates.
"""
import math

import build123d as bd

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene

SLUG, GROUP = "shark", "organics"
USES: list[str] = []
LENGTH = 1800.0
MAX_TRIANGLES = 8000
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


def solids() -> list[Solid]:
    body = _body()
    cut = _belly_cutter()
    parts: list[tuple[bd.Shape, str]] = [(body - cut, "fish_back"), (body & cut, "fish_flank")]
    tail = _plate_yz(TAIL_PTS, FIN_T)
    parts.append((tail, "fish_fin"))
    # dark trailing edge: the part of the tail behind a line, a little thicker
    edge = _plate_yz([(500, -770), (500, -1000), (-300, -1000), (-300, -800)], FIN_T + 4.0)
    parts.append((_plate_yz(TAIL_PTS, FIN_T + 4.0) & edge, "trim_black"))
    parts.append((_plate_yz(DORSAL_PTS, FIN_T), "fish_fin"))
    parts.append((_plate_yz(DORSAL2_PTS, FIN_T * 0.7), "fish_fin"))
    parts.append((_plate_yz(ANAL_PTS, FIN_T * 0.7), "fish_fin"))
    parts += [(p, "fish_fin") for p in _paired(PECT_PTS, (60.0, -85.0, 0.0), 28.0)]
    parts += [(p, "fish_fin") for p in _paired(PELVIC_PTS, (35.0, -112.0, 0.0), 20.0)]
    hh, hw = _section(770.0)
    for side in (1, -1):
        parts.append((at(bd.Sphere(11.0), x=side * hw * 0.93, y=8.0, z=770.0), "trim_black"))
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
    expect(any(r == "trim_black" for _, r in parts) and any(r == "fish_flank" for _, r in parts), "dark tail edge and pale belly")
    return [Solid(p, r, shading="smooth") for p, r in parts]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sol = solids()
    rep = export_solids_glb(sol, d / f"{SLUG}.glb", "Shark", smooth_tol_mm=0.4, smooth_ang=0.4)
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("Shark")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Smooth-shaded grey reef shark, about 1.8 m: torpedo body with grey back and pale belly, tall swept "
                   "first dorsal, long pectorals, crescent tail with a longer upper lobe and a dark trailing edge. "
                   "Static; no script.",
        "tags": ["shark", "fish", "creature", "organic", "reef", "predator"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [700, LENGTH],
        "mount": "centred on the origin, Y up, nose toward +Z",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
