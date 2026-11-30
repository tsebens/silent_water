"""Sea urchin (organics): a flattened deep-purple dome with long tapering straight spines, about 12 cm across the spines.

Concept #1231: assets/models/organics/sea_urchin/concept/. Rigid: no skeleton, script or behaviour. Frame (organics,
asset_process.md section 1): Y up, base on Y=0, centred on X/Z, front toward +Z (the urchin is round, so any way is front).

The shell is a half ellipsoid (flat underside on the floor). The spines are cones that start inside it and fan out from
a point just above the base, on a Fibonacci spiral over the sphere above a little below the horizon, so they are evenly
spread. A spine's reach is longest at the sides and shortest toward the top. Everything is smooth-shaded in one palette
role: nothing organic is darker purple than `organic_jelly_bell` (`life_violet`), so that is the nearest role.
"""
import json
import math

import build123d as bd

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "sea_urchin", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
SPAN_MM = 120.0                 # across the spines
ROLE = "organic_jelly_bell"
SHELL_R_MM = 32.0               # shell radius at the base
SHELL_H_MM = 26.0               # shell height
HUB_Y_MM = 13.0                 # spines fan out from here, inside the shell
SPINES = 90
SIDES = 10                      # triangles round a spine
RINGS, SEGS = 6, 28             # shell latitude bands and segments around
MIN_ELEV_DEG = -10.0            # lowest spine direction below the horizon
SIDE_REACH_MM = SPAN_MM / 2     # from the hub, at the horizon
TOP_REACH_MM = 38.0             # from the hub, straight up
SPINE_R_MM = 2.4                # base radius, tapering to a point
SPINE_TIP_R_MM = 0.25


def directions() -> list[tuple[float, float, float]]:
    """Unit vectors on a Fibonacci spiral from straight up down to MIN_ELEV_DEG below the horizon."""
    lo = math.sin(math.radians(MIN_ELEV_DEG))
    golden = math.pi * (3.0 - math.sqrt(5.0))
    out = []
    for i in range(SPINES):
        y = 1.0 - (1.0 - lo) * (i + 0.5) / SPINES
        r = math.sqrt(1.0 - y * y)
        a = golden * i
        out.append((r * math.cos(a), y, r * math.sin(a)))
    return out


def reach(y: float) -> float:
    """Spine length from the hub: long at the sides, shorter toward the top."""
    return SIDE_REACH_MM - (SIDE_REACH_MM - TOP_REACH_MM) * max(y, 0.0) ** 2


def _tri(a, b, c) -> bd.Face:
    return bd.Face(bd.Wire.make_polygon([bd.Vector(*a), bd.Vector(*b), bd.Vector(*c)], close=True))


def shell() -> list[bd.Face]:
    """A half ellipsoid of triangles (RINGS latitude bands, SEGS around), wound outward; the underside is open."""
    def p(i: int, j: int) -> tuple[float, float, float]:
        phi = (math.pi / 2) * i / RINGS
        th = 2 * math.pi * j / SEGS
        return (SHELL_R_MM * math.cos(phi) * math.cos(th), SHELL_H_MM * math.sin(phi),
                SHELL_R_MM * math.cos(phi) * math.sin(th))
    out = []
    for j in range(SEGS):
        for i in range(RINGS):
            a, b, c, d = p(i, j), p(i, j + 1), p(i + 1, j + 1), p(i + 1, j)
            if i == RINGS - 1:
                out.append(_tri(a, b, d))   # the crown: one triangle per segment
            else:
                out += [_tri(a, d, c), _tri(a, c, b)]
    return out


def spine(d: tuple[float, float, float]) -> list[bd.Face]:
    """A tapering cone of SIDES triangles (the base is buried in the shell), apex along d."""
    length = reach(d[1])
    plane = bd.Plane(origin=(0.0, HUB_Y_MM, 0.0), z_dir=d)
    ring = [(SPINE_R_MM * math.cos(2 * math.pi * k / SIDES), SPINE_R_MM * math.sin(2 * math.pi * k / SIDES), 0.0)
            for k in range(SIDES)]
    tip = bd.Vector(0.0, 0.0, length)
    base = [plane.from_local_coords(bd.Vector(*q)) for q in ring]
    apex = plane.from_local_coords(tip)
    return [_tri(base[k], base[(k + 1) % SIDES], apex) for k in range(SIDES)]


def solids() -> list[Solid]:
    faces = shell()
    for d in directions():
        faces += spine(d)
    return [Solid(bd.Compound(faces), ROLE, shading="smooth")]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts = solids()
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 0.5, f"base on Y=0, lowest point {lo[1]:.2f} mm")
    w = max(hi[0] - lo[0], hi[2] - lo[2])
    expect(abs(w - SPAN_MM) < 10.0, f"about 12 cm across the spines: {hi[0] - lo[0]:.0f} x {hi[2] - lo[2]:.0f} mm")
    expect(abs((hi[0] + lo[0]) / 2) < 6.0 and abs((hi[2] + lo[2]) / 2) < 6.0, "centred on X/Z")
    expect(40.0 < hi[1] < 70.0, f"flattened: {hi[1]:.0f} mm tall")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "SeaUrchin")
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("SeaUrchin")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Sea urchin: a static, rigid 12 cm across the spines, deep purple, a flattened dome with long "
                   "tapering straight spines in all directions. Sits on the floor at Y=0, centred on X/Z. No script.",
        "tags": ["sea urchin", "urchin", "spines", "organic", "seabed", "rigid"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(hi[1]),
        "mount": "sits on the floor at Y=0, centred on X/Z",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's two views (three-quarter from above, side)."""
    cams = [
        {"name": "concept_primary", "pos": [0.0, 0.25, 0.25], "look_at": [0.0, 0.02, 0.0], "fov": 40.0},
        {"name": "concept_side", "pos": [0.6, 0.03, 0.0], "look_at": [0.0, 0.03, 0.0], "ortho": 0.1},
        {"name": "concept_top", "pos": [0.0, 0.6, 0.0001], "look_at": [0.0, 0.0, 0.0], "ortho": 0.1},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
