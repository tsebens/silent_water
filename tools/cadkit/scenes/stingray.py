"""stingray: a smooth-shaded stingray about 80 cm across the wings (organics; M26.41, concept #1232). No script, no rig.

Brief: a flat diamond body with broad wing fins, two eyes on top, a long thin whip tail with a barb, sandy brown on top
and pale underneath. Centred on the origin (bounding box), Y up, front toward +Z. Palette roles only, all existing, no
new swatch: `kelp_gold` (the golden brown of the upper side and barb; the nearest existing sandy brown), `creature_bone`
(the pale underside) and `trim_black` (the eyes).

The body and tail are one ruled loft of lens-shaped rings (a domed top, a flatter underside) sampled every ~40 mm from
a Catmull-Rom curve through SECTIONS, nose to tail tip; the wings are the rings' width, the tail the rings that shrink to
a thread and rise toward the tip. Each ring is cut along its own centre line into a top loft and an underside loft, so
the two colours meet in a clean edge round the wing rim.
"""
import math

import build123d as bd

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene

SLUG, GROUP = "stingray", "organics"
USES: list[str] = []
SPAN = 800.0
MAX_TRIANGLES = 8000
# (z, top height, underside depth, half width, as built before centring), nose to tail tip, in mm
SECTIONS = [(300.0, 3.0, 2.0, 3.0), (275.0, 14.0, 6.0, 55.0), (210.0, 28.0, 10.0, 140.0), (110.0, 40.0, 14.0, 255.0),
            (10.0, 46.0, 16.0, 350.0), (-60.0, 44.0, 15.0, 400.0), (-130.0, 34.0, 12.0, 320.0),
            (-200.0, 22.0, 9.0, 170.0), (-260.0, 14.0, 7.0, 45.0), (-320.0, 11.0, 9.0, 20.0),
            (-420.0, 9.0, 9.0, 12.0), (-600.0, 6.5, 6.5, 7.5), (-800.0, 4.5, 4.5, 5.0), (-950.0, 3.0, 3.0, 3.0)]
RISE_FROM, RISE = -320.0, 130.0        # the tail lifts by RISE mm by the tip, on a smooth curve from RISE_FROM
RING = 24                               # points per ring (half of them on each side)
STEP = 40.0
DOME = 0.75                             # < 1 fills out the cross-section
BARB_PTS = [(-390.0, 0.0), (-405.0, 34.0), (-470.0, 0.0)]          # (z, height above the tail), a thin triangle
BARB_T = 3.0
EYE_X, EYE_R = 62.0, 13.0


def _cr(p0: float, p1: float, p2: float, p3: float, t: float) -> float:
    return 0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3)


def _section(z: float) -> tuple[float, float, float]:
    """Top height, underside depth and half width at z, on a Catmull-Rom curve through SECTIONS."""
    s = SECTIONS
    for i in range(len(s) - 1):
        if s[i + 1][0] <= z <= s[i][0]:
            a, b = s[max(i - 1, 0)], s[min(i + 2, len(s) - 1)]
            t = (s[i][0] - z) / (s[i][0] - s[i + 1][0])
            return tuple(max(_cr(a[k], s[i][k], s[i + 1][k], b[k], t), 1.0) for k in (1, 2, 3))
    raise ValueError(f"z {z} is outside the body")


def _lift(z: float) -> float:
    """The height of the centre line: flat over the body, rising along the tail."""
    if z >= RISE_FROM:
        return 0.0
    u = (RISE_FROM - z) / (RISE_FROM - SECTIONS[-1][0])
    return RISE * u * u


def _zs() -> list[float]:
    top, bot = SECTIONS[0][0], SECTIONS[-1][0]
    n = int((top - bot) / STEP)
    return [top + (bot - top) * i / n for i in range(n + 1)]


def _half(z: float, upper: bool) -> bd.Wire:
    """The upper (or lower) half of the ring at z, closed along the centre line."""
    hu, hl, hw = _section(z)
    c = _lift(z)
    h = hu if upper else hl
    n = RING // 2
    pts = []
    for k in range(n + 1):
        t = math.pi * k / n
        y = h * math.sin(t) ** DOME
        pts.append(bd.Vector(hw * math.cos(t), c + (y if upper else -y), z))
    return bd.Wire.make_polygon(pts, close=True)


def _loft(upper: bool) -> bd.Shape:
    return bd.Solid.make_loft([_half(z, upper) for z in _zs()], ruled=True)


def solids() -> list[Solid]:
    parts: list[tuple[bd.Shape, str]] = [(_loft(True), "kelp_gold"), (_loft(False), "creature_bone")]
    # the barb: a thin triangular plate standing on the tail, near its root
    face = bd.Face(bd.Wire.make_polygon([bd.Vector(0, _lift(z) + 6.0 + y, z) for z, y in BARB_PTS], close=True))
    parts.append((at(bd.extrude(face, amount=BARB_T, dir=(1, 0, 0)), x=-BARB_T / 2), "kelp_gold"))
    # two eyes on the top, near the front, standing a little proud of the dome
    for side in (1, -1):
        z = 190.0
        hu, _, hw = _section(z)
        top = hu * math.sin(math.acos(EYE_X / hw)) ** DOME     # the dome's height under the eye
        parts.append((at(bd.Sphere(EYE_R), x=side * EYE_X, y=top, z=z), "trim_black"))
    lo = [min(bbox_mm(p)[0][i] for p, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _ in parts) for i in range(3)]
    d = [-(lo[i] + hi[i]) / 2 for i in range(3)]
    parts = [(at(p, x=d[0], y=d[1], z=d[2]), r) for p, r in parts]
    lo = [min(bbox_mm(p)[0][i] for p, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _ in parts) for i in range(3)]
    span = hi[0] - lo[0]
    expect(0.9 * SPAN <= span <= 1.1 * SPAN, f"stingray {span:.0f} mm across the wings; the brief says about {SPAN:.0f}")
    expect(all(abs(lo[i] + hi[i]) < 1.0 for i in range(3)), f"stingray bounds {lo}..{hi} are not centred on the origin")
    expect(hi[2] - lo[2] > span, "the tail makes the Z length longer than the wingspan")
    expect(hi[1] - lo[1] < 0.3 * span, "a flat body: its height is well under a third of the span")
    nose = bbox_mm(parts[0][0])
    expect(nose[1][2] - hi[2] > -0.01, "the nose is the +Z end")
    eyes = [p for p, r in parts if r == "trim_black"]
    expect(len(eyes) == 2 and all(bbox_mm(e)[0][1] > 0 or bbox_mm(e)[1][1] > d[1] for e in eyes), "two eyes on top")
    return [Solid(p, r, shading="smooth") for p, r in parts]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts = solids()
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "Stingray", smooth_tol_mm=0.4, smooth_ang=0.4)
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("Stingray")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Smooth-shaded stingray, about 80 cm across the wings: flat diamond body with broad wing fins, two "
                   "eyes on top, a long thin whip tail with a barb, sandy brown above and pale below. Static, no script.",
        "tags": ["stingray", "ray", "fish", "creature", "organic", "reef", "sand"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [SPAN, 1250.0],
        "mount": "centred on the origin, Y up, front toward +Z",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
