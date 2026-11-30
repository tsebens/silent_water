"""sailfish: a smooth-shaded sailfish about 2.5 m bill tip to tail tip (organics; M26.46, concept #1235). No script, no rig.

Brief: long streamlined body, a long sharp bill, a huge sail-like dorsal fin along most of the back, deeply forked
crescent tail, dark blue back and silver belly. Centred on the origin (bounding box), Y up, nose toward +Z. Palette
roles only, all existing, no new swatch: `fish_back` (the blue-grey back, the sail, tail and pectoral fins),
`fish_flank` (the silver belly), `fish_fin` (the small anal and second dorsal fins) and `trim_black` (the eyes).

The body and bill are one ruled loft of elliptical rings (narrow side to side) sampled every ~60 mm from a Catmull-Rom
curve through SECTIONS, so the silhouette is smooth. The belly is the body, behind the head, cut along a line that
follows its depth. Fins are plates.
"""
import math

import build123d as bd

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene

SLUG, GROUP = "sailfish", "organics"
USES: list[str] = []
LENGTH = 2500.0
MAX_TRIANGLES = 8000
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


def solids() -> list[Solid]:
    body = _body()
    cut = _belly_cutter()
    parts: list[tuple[bd.Shape, str]] = [(body - cut, "fish_back"), (body & cut, "fish_flank")]
    parts.append((_plate_yz(TAIL_PTS, FIN_T), "fish_back"))
    parts.append((_plate_yz(SAIL_PTS, FIN_T), "fish_back"))                       # 3: the sail
    parts.append((_plate_yz(SAIL2_PTS, FIN_T * 0.7), "fish_fin"))
    parts.append((_plate_yz(ANAL_PTS, FIN_T * 0.7), "fish_fin"))
    parts += [(p, "fish_back") for p in _paired(PECT_PTS, (55.0, -85.0, 0.0), 35.0)]
    parts += [(p, "fish_fin") for p in _paired(PELVIC_PTS, (22.0, -125.0, 0.0), 20.0)]
    hh, hw = _section(730.0)
    for side in (1, -1):
        parts.append((at(bd.Sphere(15.0), x=side * hw * 0.95, y=10.0, z=730.0), "trim_black"))
    lo = [min(bbox_mm(p)[0][i] for p, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _ in parts) for i in range(3)]
    d = [-(lo[i] + hi[i]) / 2 for i in range(3)]
    parts = [(at(p, x=d[0], y=d[1], z=d[2]), r) for p, r in parts]
    lo = [min(bbox_mm(p)[0][i] for p, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _ in parts) for i in range(3)]
    length = hi[2] - lo[2]
    expect(0.95 * LENGTH <= length <= 1.05 * LENGTH, f"sailfish {length:.0f} mm long; the brief says about {LENGTH:.0f}")
    expect(all(abs(lo[i] + hi[i]) < 1.0 for i in range(3)), f"sailfish bounds {lo}..{hi} are not centred on the origin")
    expect(length > 2 * (hi[1] - lo[1]) and length > hi[0] - lo[0], "the longest side is Z, bill to tail")
    nose = bbox_mm(parts[0][0])
    expect(nose[1][2] - hi[2] > -0.01, "the bill tip is the +Z end")
    sail = bbox_mm(parts[3][0])
    expect(sail[1][1] >= hi[1] - 0.01, "the sail is the top of the fish: Y up")
    expect(sail[1][2] - sail[0][2] > 0.3 * length, "the sail runs along most of the back")
    expect(any(r == "fish_flank" for _, r in parts) and sum(r == "trim_black" for _, r in parts) == 2, "silver belly, two eyes")
    return [Solid(p, r, shading="smooth") for p, r in parts]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    rep = export_solids_glb(solids(), d / f"{SLUG}.glb", "Sailfish", smooth_tol_mm=0.4, smooth_ang=0.4)
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("Sailfish")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Smooth-shaded sailfish, about 2.5 m bill to tail: long streamlined body, long sharp bill, huge "
                   "sail-like dorsal fin along the back, deeply forked crescent tail, dark blue back and silver belly. "
                   "Static, no script.",
        "tags": ["sailfish", "fish", "creature", "organic", "open-water", "predator"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [900, LENGTH],
        "mount": "centred on the origin, Y up, nose toward +Z",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
