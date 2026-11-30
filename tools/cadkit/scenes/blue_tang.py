"""blue_tang: a smooth-shaded blue tang (organics), static (M26.21, concept #1223). No script, no rig.

Brief: about 25 cm nose to tail, centred on the origin, Y up, nose toward +Z. A flat oval royal-blue body, a black
marking along the back that sweeps down to the tail root around a blue oval, a bright yellow lunate tail, small
pectoral, dorsal and anal fins and a small mouth. Palette roles only: `fish_blue` and `fish_yellow` (new roles on the new
swatches `tang_blue` and `tang_yellow`) and `trim_black`. All solids are smooth-shaded.

The marking is a thin partial loft of the body's own sections, pushed out a little, so it follows the flank.
"""
import math

import build123d as bd

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene

SLUG, GROUP = "blue_tang", "organics"
USES: list[str] = []
LENGTH = 250.0
MAX_TRIANGLES = 8000
# (z, half height, half width), nose to tail root (mm, before centring)
SECTIONS = [(125.0, 2.0, 2.0), (120.0, 12.0, 5.0), (108.0, 27.0, 9.0), (90.0, 40.0, 12.0), (60.0, 47.0, 13.5),
            (25.0, 48.0, 13.5), (-10.0, 43.0, 12.0), (-40.0, 30.0, 9.0), (-60.0, 15.0, 6.0), (-75.0, 8.0, 4.0)]
RING = 20
MARK_PTS = 9                                      # points across the marking's arc
MARK_PUSH = 0.7
FIN_T = 1.4
TAIL_PTS = [(6, -70), (14, -88), (28, -108), (40, -125), (27, -121), (14, -116), (0, -113),
            (-14, -116), (-27, -121), (-40, -125), (-28, -108), (-14, -88), (-6, -70)]       # (y, z)
PECT_PTS = [(-2, 62), (-5, 50), (-16, 42), (-24, 46), (-18, 56), (-10, 62)]
PECT_EDGE_PTS = [(-14, 42.5), (-24, 46), (-21, 50), (-15, 46)]


def _lerp_section(z: float) -> tuple[float, float]:
    for (z0, h0, w0), (z1, h1, w1) in zip(SECTIONS, SECTIONS[1:]):
        if z1 <= z <= z0:
            t = (z0 - z) / (z0 - z1)
            return h0 + (h1 - h0) * t, w0 + (w1 - w0) * t
    raise ValueError(f"z {z} is outside the body")


def _ring(z: float, hh: float, hw: float) -> bd.Wire:
    pts = [bd.Vector(hw * math.cos(2 * math.pi * k / RING), hh * math.sin(2 * math.pi * k / RING), z) for k in range(RING)]
    return bd.Wire.make_polygon(pts, close=True)


def _mark_arc(z: float) -> tuple[float, float]:
    """Degrees (from +X, upward) the marking spans at z: the back forward, widening to the whole peduncle at the tail."""
    t = min(1.0, max(0.0, (35.0 - z) / 105.0))
    return 22.0 - 22.0 * t * t, 135.0 + 45.0 * t * t


def _marking() -> bd.Shape:
    zs = sorted({z for z in [74.0 - 4.0 * i for i in range(38)] + [-75.0]}, reverse=True)
    wires = []
    for z in zs:
        hh, hw = _lerp_section(z)
        a0, a1 = _mark_arc(z)
        pts = []
        for i in range(MARK_PTS):
            a = math.radians(a0 + (a1 - a0) * i / (MARK_PTS - 1))
            pts.append(bd.Vector((hw + MARK_PUSH) * math.cos(a), (hh + MARK_PUSH) * math.sin(a), z))
        wires.append(bd.Wire.make_polygon(pts, close=True))
    return bd.Solid.make_loft(wires, ruled=True)


def _plate(pts: list[tuple[float, float]], thick: float = FIN_T) -> bd.Shape:
    """A plate in the YZ plane from (y, z) points, `thick` about X=0."""
    face = bd.Face(bd.Wire.make_polygon([bd.Vector(0, y, z) for y, z in pts], close=True))
    return at(bd.extrude(face, amount=thick, dir=(1, 0, 0)), x=-thick / 2)


def _median_fin(z0: float, z1: float, rise: float, sign: int) -> bd.Shape:
    """A dorsal (sign 1) or anal (-1) fin whose base sits just inside the body from z0 to z1 (z0 > z1)."""
    zs = [z0 + (z1 - z0) * i / 8 for i in range(9)]
    base = [(sign * (_lerp_section(z)[0] - 3.0), z) for z in zs]
    top = []
    for i, z in enumerate(zs):
        t = i / 8
        h = rise * (0.55 + 0.45 * math.sin(math.pi * min(1.0, t * 1.1)))
        top.append((sign * (_lerp_section(z)[0] + h), z))
    return _plate(base + top[::-1])


def _paired(pts: list[tuple[float, float]], root_x: float, lean: float, thick: float) -> list[bd.Shape]:
    y0 = pts[0][0]
    return [at(at(at(_plate(pts, thick), y=-y0), rz=s * lean), x=s * root_x, y=y0) for s in (1, -1)]


def solids() -> list[Solid]:
    parts: list = [(bd.Solid.make_loft([_ring(*s) for s in SECTIONS], ruled=True), "fish_blue"),
                   (_marking(), "trim_black")]
    # the blue oval inside the marking, standing a hair proud of it on each flank
    hh, hw = _lerp_section(36.0)
    oy = hh * 0.5
    ox = hw * math.sqrt(1 - (oy / hh) ** 2)
    oval_pts = [bd.Vector(0, 11.0 * math.sin(2 * math.pi * k / 16), 20.0 * math.cos(2 * math.pi * k / 16)) for k in range(16)]
    oval = bd.extrude(bd.Face(bd.Wire.make_polygon(oval_pts, close=True)), amount=3.0, dir=(1, 0, 0))
    for side in (1, -1):
        parts.append((at(oval, x=(ox + MARK_PUSH + 0.3) if side > 0 else -(ox + MARK_PUSH + 0.3) - 3.0, y=oy, z=36.0), "fish_blue"))
    parts += [(_plate(TAIL_PTS, FIN_T + 0.4), "fish_yellow"),
              (_median_fin(62.0, -62.0, 10.0, 1), "fish_blue"), (_median_fin(30.0, -58.0, 8.0, -1), "fish_blue")]
    for pair, role in ((_paired(PECT_PTS, 11.5, 12.0, FIN_T), "fish_blue"),
                                    (_paired(PECT_EDGE_PTS, 11.5, 12.0, FIN_T + 0.6), "fish_yellow")):
        parts += [(f, role) for f in pair]
    for side in (1, -1):
        hh, hw = _lerp_section(100.0)
        parts.append((at(bd.Sphere(3.6), x=side * hw * 0.93, y=hh * 0.28, z=100.0), "trim_black"))
    parts.append((at(bd.Sphere(2.2), y=-3.0, z=121.5), "trim_black"))
    lo = [min(bbox_mm(p)[0][i] for p, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _ in parts) for i in range(3)]
    d = [-(lo[i] + hi[i]) / 2 for i in range(3)]
    parts = [(at(p, x=d[0], y=d[1], z=d[2]), r) for p, r in parts]
    lo = [min(bbox_mm(p)[0][i] for p, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _ in parts) for i in range(3)]
    length = hi[2] - lo[2]
    expect(240.0 <= length <= 260.0, f"blue tang {length:.0f} mm long; the brief says about 250")
    expect(all(abs(lo[i] + hi[i]) < 1.0 for i in range(3)), f"blue tang bounds {lo}..{hi} are not centred on the origin")
    expect(length > hi[1] - lo[1] and length > hi[0] - lo[0], "the longest side is Z, nose to tail")
    body = bbox_mm(parts[0][0])
    expect(body[1][2] > 0 > body[0][2] and abs(body[1][2] - hi[2]) < 0.01, "the body's nose is the +Z end and the tail is at -Z")
    tail = bbox_mm(parts[4][0])
    expect(tail[0][2] < body[0][2] - 30.0, "the tail stands behind the body, at -Z")
    expect(sum(1 for _, r in parts if r == "fish_yellow") >= 3, "a yellow tail and yellow pectoral edges")
    expect(hi[1] - lo[1] > 0.35 * length, "a deep body: the flat oval is at least a third as tall as it is long")
    return [Solid(p, r, shading="smooth") for p, r in parts]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sol = solids()
    rep = export_solids_glb(sol, d / f"{SLUG}.glb", "BlueTang", smooth_tol_mm=0.1, smooth_ang=0.4)
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("BlueTang")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Smooth-shaded blue tang, about 25 cm: flat oval royal-blue body, black back marking around a blue "
                   "oval, bright yellow lunate tail, small pectoral, dorsal and anal fins, small mouth. No script, no rig.",
        "tags": ["blue tang", "fish", "creature", "organic", "reef"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [60, LENGTH],
        "mount": "centred on the origin, Y up, nose toward +Z",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
