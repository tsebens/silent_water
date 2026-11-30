"""cauliflower_jelly: a static cauliflower jellyfish (organics), about 40 cm across the bell, centred on the origin,
Y up, front toward +Z.

Concept (#1227): a firm, rounded purple-blue bell covered in warty bumps, a thick cluster of frilly brown and orange oral
arms hanging beneath it, and a few thin trailing filaments. Smooth-shaded throughout. Modelled Z-up (the bell's axis is
Z) and turned into Y-up at the end.

Roles: the bell `organic_jelly_bell` (a new role, on the existing `life_violet` swatch: nothing organic was blue-violet), the
arms `creature_shell` (rust brown) with lobe tips in `organic_ochre` (orange), the filaments `creature_bone`.
"""
import json
import math

import build123d as bd

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb, prism
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "cauliflower_jelly", "organics"
USES: list[str] = []

BELL, ARMS_ROLE, TIP, FILAMENT = "organic_jelly_bell", "creature_shell", "organic_ochre", "creature_bone"
BELL_R = 200.0                                   # bell radius (mm): 40 cm across
OUTER = [(0.0, 175.0), (50.0, 171.0), (105.0, 155.0), (150.0, 123.0), (182.0, 80.0), (196.0, 45.0), (200.0, 30.0)]
INNER = [(190.0, 25.0), (150.0, 40.0), (90.0, 60.0), (40.0, 75.0), (0.0, 80.0)]     # underside, rim to centre
WARTS, WART_R = 26, (6.0, 12.0)
LOBES_PER_ARM, ARM_COUNT, ARM_RADIUS = 4, 6, 80.0
MAX_TRIANGLES = 8000
SMOOTH_TOL, SMOOTH_ANG = 1.8, 0.8


def _bell() -> bd.Shape:
    """The bell, revolved in 12 sectors so each stays finely tessellated (one big revolve comes out faceted)."""
    parts = []
    for k in range(12):
        with bd.BuildPart() as b:
            with bd.BuildSketch(bd.Plane.XZ):
                with bd.BuildLine():
                    bd.Spline(*OUTER, tangents=[(1, 0), (0.1, -1)])
                    bd.Line(OUTER[-1], INNER[0])
                    bd.Spline(*INNER, tangents=[(-1, 0.4), (-1, 0)])
                    bd.Line(INNER[-1], OUTER[0])
                bd.make_face()
            bd.revolve(axis=bd.Axis.Z, revolution_arc=30.0)
        parts.append(b.part.rotate(bd.Axis.Z, 30.0 * k))
    return bd.Compound(parts)


def _surface_z(r: float) -> float:
    for (r0, z0), (r1, z1) in zip(OUTER, OUTER[1:]):
        if r0 <= r <= r1:
            return z0 + (z1 - z0) * (r - r0) / (r1 - r0)
    return OUTER[-1][1]


def _warts() -> list[bd.Shape]:
    """Round bumps on the bell's top, spread on a golden-angle spiral, each sunk a third into the surface."""
    out = []
    for i in range(WARTS):
        f = (i + 0.5) / WARTS
        r = 175.0 * math.sqrt(f)
        a = i * 2.399963
        wr = WART_R[0] + (WART_R[1] - WART_R[0]) * (0.5 + 0.5 * math.sin(i * 5.1))
        # the surface slope tips the bump's centre; sink it so it reads as a bump, not a ball
        z = _surface_z(r) - wr * 0.45
        out.append(bd.Solid.make_sphere(wr).moved(bd.Location((r * math.cos(a), r * math.sin(a), z))))
    return out


def _lobes() -> tuple[list[bd.Shape], list[bd.Shape]]:
    """Frilly oral arms: eight vertical clusters of overlapping lobes hanging from the underside; (body, tips)."""
    body, tips = [], []
    for k in range(ARM_COUNT):
        a = 2 * math.pi * k / ARM_COUNT
        for j in range(LOBES_PER_ARM):
            # lobes step down the arm, wobbling sideways so the edge is ragged
            wob = 9.0 * math.sin(j * 2.3 + k * 1.7)
            rr = ARM_RADIUS + 8.0 * math.cos(j * 1.9 + k) + (6.0 if j % 2 else 0.0)
            z = 60.0 - j * 52.0
            r = 44.0 - 4.0 * j + 3.0 * math.sin(k + j)
            x = rr * math.cos(a) - wob * math.sin(a)
            y = rr * math.sin(a) + wob * math.cos(a)
            sph = bd.Solid.make_sphere(r).moved(bd.Location((x, y, z)))
            (tips if j == LOBES_PER_ARM - 1 else body).append(sph)
    return body, tips


def _filaments() -> list[bd.Shape]:
    out = []
    for i in range(7):
        a = 2 * math.pi * i / 7 + 0.3
        rr = 45.0 + 18.0 * math.sin(i * 2.1)
        ln = 120.0 + 40.0 * math.sin(i * 3.3)
        out.append(at(prism(4, 2.5, ln), rr * math.cos(a), rr * math.sin(a), -150.0 - ln + 20.0))
    return out


def up(shape: bd.Shape) -> bd.Shape:
    """Z-up modelling frame to Y-up."""
    return shape.rotate(axis=bd.Axis.X, angle=-90)


def solids() -> list[Solid]:
    bell = _bell()
    warts = _warts()
    body, tips = _lobes()
    fil = _filaments()
    # a thick trunk joining the bell to the arms
    trunk = at(prism(10, 42.0, 80.0), 0, 0, -10.0)
    bell_part = bd.Compound([bell] + warts)
    allshapes = [bell_part, *body, *tips, trunk, *fil]
    boxes = [bbox_mm(s) for s in allshapes]
    lo = [min(b[0][c] for b in boxes) for c in range(3)]
    hi = [max(b[1][c] for b in boxes) for c in range(3)]
    blo, bhi = bbox_mm(bell)
    diam = bhi[0] - blo[0]
    expect(380.0 <= diam <= 420.0, f"bell {diam:.0f} mm across; the concept says about 400")
    expect(len(bell.solids()) == 12, "the bell is twelve sector solids")
    expect(hi[0] - lo[0] <= 440.0 and hi[1] - lo[1] <= 440.0, "warts stay on the bell: nothing wider than the rim by much")
    for w in warts:
        expect(bbox_mm(w)[1][2] > _surface_z(math.hypot(*[(bbox_mm(w)[0][c] + bbox_mm(w)[1][c]) / 2 for c in (0, 1)])),
               "each wart shows above the bell's top")
    shift = bd.Location((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -(lo[2] + hi[2]) / 2))

    def mk(shape, role):
        return Solid(up(shape.moved(shift)), role, shading="smooth")
    return ([mk(bell_part, BELL), mk(bd.Compound(body + [trunk]), ARMS_ROLE), mk(bd.Compound(tips), TIP)]
            + [mk(bd.Compound(fil), FILAMENT)])


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts = solids()
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "CauliflowerJelly", smooth_tol_mm=SMOOTH_TOL, smooth_ang=SMOOTH_ANG)
    tris = rep["triangles"]
    lo, hi = rep["bbox_m"]
    expect(0.38 <= hi[0] - lo[0] <= 0.44 and 0.38 <= hi[2] - lo[2] <= 0.44,
           f"exported {hi[0] - lo[0]:.3f} x {hi[2] - lo[2]:.3f} m; bell about 0.40 m across")
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the arc allows {MAX_TRIANGLES}")
    s = Scene("CauliflowerJelly")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Cauliflower jelly, 40 cm across the bell: a firm rounded purple-blue bell covered in warty bumps, a thick "
                   "cluster of frilly brown and orange oral arms and a few trailing filaments. Smooth-shaded, static, no script.",
        "tags": ["organic", "jelly", "cauliflower jelly", "jellyfish", "creature"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [400.0, 400.0],
        "stand_out_mm": round((hi[1] - lo[1]) * 1000.0, 1),
        "mount": "centred on the origin, Y up, front toward +Z; static, no behaviour",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    c = [0.0, 0.0, 0.0]
    cams = [
        {"name": "concept_primary", "pos": [0.0, 0.35, 0.8], "look_at": c, "fov": 40.0},
        {"name": "concept_side", "pos": [0.0, 0.0, 1.4], "look_at": c, "ortho": 0.5},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
