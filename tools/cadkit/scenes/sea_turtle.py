"""sea_turtle: a smooth-shaded green sea turtle about 1 m nose to tail (organics; M26.50, concept #1236). No script, no rig.

Brief: an oval domed shell with scutes, a pale underside, long paddle front flippers, shorter rear flippers and a blunt
head, olive-brown on top. Centred on the origin (bounding box), Y up, front toward +Z. Palette roles only, all
existing, no new swatch: `kelp_gold` (the olive-brown shell), `kelp_olive` (head, flippers, scute ribs),
`creature_bone` (the pale underside, the plastron) and `trim_black` (the eyes).

Every body part is a ruled loft of elliptical rings: the shell as a domed top and a flatter underside cut along the
rim (so the two colours meet in a clean edge), the head and neck as one tube, each flipper as a paddle along X that is
then swept back and drooped. The scutes are thin raised ribs: slices of a slightly larger dome across the shell.
"""
import math

import build123d as bd

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene

SLUG, GROUP = "sea_turtle", "organics"
USES: list[str] = []
LENGTH = 1000.0
MAX_TRIANGLES = 8000
RING = 24
STEP = 30.0
# shell: (z, dome height, underside depth, half width), rear to front, in mm
SHELL = [(-310.0, 4.0, 3.0, 4.0), (-290.0, 70.0, 20.0, 150.0), (-200.0, 135.0, 40.0, 235.0), (-60.0, 175.0, 55.0, 280.0),
         (80.0, 180.0, 58.0, 285.0), (200.0, 150.0, 48.0, 245.0), (290.0, 95.0, 30.0, 170.0), (335.0, 4.0, 3.0, 4.0)]
DOME = 0.8
SCUTE_Z = [-210.0, -100.0, 10.0, 120.0, 225.0]   # the transverse ribs
RIB_W, RIB_UP = 7.0, 7.0
# head and neck: (z, centre y, half width, half height), rear to front
HEAD = [(230.0, 40.0, 70.0, 60.0), (330.0, 55.0, 62.0, 56.0), (400.0, 70.0, 58.0, 52.0), (460.0, 62.0, 48.0, 42.0),
        (505.0, 52.0, 30.0, 26.0), (525.0, 48.0, 12.0, 10.0)]
EYE_R = 11.0
# paddle: (x along the flipper, half chord, half thickness), root to tip, and where it attaches
FRONT = [(0.0, 90.0, 22.0), (120.0, 80.0, 17.0), (260.0, 52.0, 12.0), (380.0, 28.0, 8.0), (430.0, 4.0, 3.0)]
REAR = [(0.0, 60.0, 18.0), (80.0, 58.0, 13.0), (160.0, 40.0, 9.0), (210.0, 4.0, 3.0)]
FRONT_AT = (190.0, -20.0, 160.0)    # x (side), y, z
REAR_AT = (140.0, -5.0, -230.0)


def _cr(p0: float, p1: float, p2: float, p3: float, t: float) -> float:
    return 0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3)


def _interp(table: list[tuple[float, ...]], z: float) -> tuple[float, ...]:
    """The table's values at z on a Catmull-Rom curve; table is sorted by z (either direction), column 0 is z."""
    s = table
    sign = 1.0 if s[-1][0] > s[0][0] else -1.0
    for i in range(len(s) - 1):
        if sign * s[i][0] <= sign * z <= sign * s[i + 1][0]:
            a, b = s[max(i - 1, 0)], s[min(i + 2, len(s) - 1)]
            t = (z - s[i][0]) / (s[i + 1][0] - s[i][0])
            return tuple(max(_cr(a[k], s[i][k], s[i + 1][k], b[k], t), 1.0) for k in range(1, len(s[0])))
    raise ValueError(f"z {z} is outside the table")


def _zs(table: list[tuple[float, ...]], step: float) -> list[float]:
    lo, hi = table[0][0], table[-1][0]
    n = max(int(abs(hi - lo) / step), 2)
    return [lo + (hi - lo) * i / n for i in range(n + 1)]


def _half(z: float, upper: bool, grow: float = 0.0) -> bd.Wire:
    hu, hl, hw = _interp(SHELL, z)
    h = (hu if upper else hl) + (grow if upper else 0.0)
    w = hw + (grow if upper else 0.0)
    n = RING // 2
    pts = []
    for k in range(n + 1):
        t = math.pi * k / n
        y = h * math.sin(t) ** DOME
        pts.append(bd.Vector(w * math.cos(t), y if upper else -y, z))
    return bd.Wire.make_polygon(pts, close=True)


def _shell(upper: bool) -> bd.Shape:
    return bd.Solid.make_loft([_half(z, upper) for z in _zs(SHELL, STEP)], ruled=True)


def _rib(z: float) -> bd.Shape:
    """A thin raised slice of a slightly larger dome across the shell at z."""
    return bd.Solid.make_loft([_half(z + dz, True, RIB_UP) for dz in (-RIB_W / 2, RIB_W / 2)], ruled=True)


def _ellipse(cx: float, cy: float, cz: float, a: float, b: float, along: str) -> bd.Wire:
    pts = []
    for k in range(RING):
        t = 2 * math.pi * k / RING
        if along == "z":
            pts.append(bd.Vector(cx + a * math.cos(t), cy + b * math.sin(t), cz))
        else:
            pts.append(bd.Vector(cx, cy + b * math.sin(t), cz + a * math.cos(t)))
    return bd.Wire.make_polygon(pts, close=True)


def _head() -> bd.Shape:
    rings = []
    for z in _zs(HEAD, 25.0):
        cy, hw, hh = _interp(HEAD, z)
        rings.append(_ellipse(0.0, cy, z, hw, hh, "z"))
    return bd.Solid.make_loft(rings, ruled=True)


def _paddle(table: list[tuple[float, float, float]], side: int) -> bd.Shape:
    rings = []
    for x, c, t in table:
        rings.append(_ellipse(side * x, 0.0, 0.0, c, t, "x"))
    return bd.Solid.make_loft(rings, ruled=True)


def _flipper(table, anchor, side: int, sweep: float, droop: float) -> bd.Shape:
    x, y, z = anchor
    return at(_paddle(table, side), x=side * x, y=y, z=z, ry=sweep * side, rz=-droop * side)


def solids() -> list[Solid]:
    parts: list[tuple[bd.Shape, str]] = [(_shell(True), "kelp_gold"), (_shell(False), "creature_bone"), (_head(), "kelp_olive")]
    for z in SCUTE_Z:
        parts.append((_rib(z), "kelp_olive"))
    for side in (1, -1):
        parts.append((_flipper(FRONT, FRONT_AT, side, 38.0, 22.0), "kelp_olive"))
        parts.append((_flipper(REAR, REAR_AT, side, 55.0, 8.0), "kelp_olive"))
        cy, hw, _ = _interp(HEAD, 455.0)
        parts.append((at(bd.Sphere(EYE_R), x=side * (hw - 2.0), y=cy + 10.0, z=455.0), "trim_black"))
    lo = [min(bbox_mm(p)[0][i] for p, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _ in parts) for i in range(3)]
    d = [-(lo[i] + hi[i]) / 2 for i in range(3)]
    parts = [(at(p, x=d[0], y=d[1], z=d[2]), r) for p, r in parts]
    lo = [min(bbox_mm(p)[0][i] for p, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _ in parts) for i in range(3)]
    length = hi[2] - lo[2]
    expect(0.9 * LENGTH <= length <= 1.1 * LENGTH, f"sea turtle {length:.0f} mm long; the brief says about {LENGTH:.0f}")
    expect(all(abs(lo[i] + hi[i]) < 1.0 for i in range(3)), f"sea turtle bounds {lo}..{hi} are not centred on the origin")
    expect(hi[0] - lo[0] > 0.8 * length, "the front flippers reach out wider than the shell")
    expect(hi[1] - lo[1] < 0.5 * length, "a low body: its height is under half its length")
    head = bbox_mm(parts[2][0])
    expect(head[1][2] > hi[2] - 1.0, "the head is the +Z end")
    eyes = [p for p, r in parts if r == "trim_black"]
    expect(len(eyes) == 2, "two eyes")
    return [Solid(p, r, shading="smooth") for p, r in parts]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts = solids()
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "SeaTurtle", smooth_tol_mm=0.4, smooth_ang=0.4)
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("SeaTurtle")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Smooth-shaded green sea turtle, about 1 m long: oval domed olive-brown shell with scute ribs, pale "
                   "underside, long paddle front flippers, shorter rear flippers, blunt head. Static, no script.",
        "tags": ["sea turtle", "turtle", "reptile", "creature", "organic", "reef"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [1000.0, 1000.0],
        "mount": "centred on the origin, Y up, front toward +Z",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
