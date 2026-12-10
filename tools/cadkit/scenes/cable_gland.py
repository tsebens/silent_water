"""cable_gland: a heavy cable gland, a vault's entry for an armoured cable. A facility part (docs/asset_process.md, 10.1).

Three named sizes, one scene each, matching the site programs' gland radii: field 0.57 m, trunk 0.78 m, hub 1.43 m. Each is
1.0 m tall. Frame: the cable axis through the origin (centred on X and Z), floor at Y=0. A flanged concrete collar (the
flange radius is the size's radius) carries a steel clamp ring, and a black armoured cable stub, sized from the cable gauge
table (assets/network/cable_gauges.json) for its size, rises from the collar to Y = 1.0 m. The `Cable` Marker3D is the stub's end on the axis, (0, 1.0, 0): the cable's exit point, where the gland is
anchored. Static; no script. Parameters in millimetres.
"""
import json

from cadkit import cable_gauges
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, prism
from cadkit.library import note, out_dir, res, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "cable_gland", "facility_parts"
USES: list[str] = []
SIZES = {"field": 570.0, "trunk": 780.0, "hub": 1430.0}   # flange radius, mm
HEIGHT = 1000.0
RING_H = 80.0
FLANGE_H = RING_H * 1.5    # derived: a bare literal would match the field cable diameter
COLLAR_H = 700.0           # collar top; the clamp ring sits on it
STUB_TOP = HEIGHT
SIDES = 16
BUDGET = 1000
TOL = 0.02 * 1000.0


def up(shape):
    return at(shape, rx=-90.0)


def solids_for(name: str, r: float) -> list[Solid]:
    collar_r, ring_r = 0.72 * r, 0.52 * r
    stub_r = cable_gauges.diameter_mm(name) / 2.0
    stub_sides = cable_gauges.sides(name)
    flange = up(prism(SIDES, r, FLANGE_H, rotation_deg=0.0))
    collar = at(up(prism(SIDES, collar_r, COLLAR_H - FLANGE_H, chamfer_top=15.0, rotation_deg=0.0)), y=FLANGE_H)
    ring = at(up(prism(8, ring_r, RING_H, rotation_deg=0.0)), y=COLLAR_H)
    stub = at(up(prism(stub_sides, stub_r, STUB_TOP - COLLAR_H, rotation_deg=0.0)), y=COLLAR_H)
    return [Solid(flange, "concrete_dark"), Solid(collar, "concrete"), Solid(ring, "infra_metal"), Solid(stub, "trim_black")]


def corner_span(solid: Solid) -> float:
    """Corner-to-corner width of a prism stood along Y: the larger of its X and Z extents."""
    lo, hi = bbox_mm(solid.shape)
    return max(hi[0] - lo[0], hi[2] - lo[2])


def checks(name: str, r: float, solids: list[Solid]) -> None:
    lo = [min(bbox_mm(s.shape)[0][i] for s in solids) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in solids) for i in range(3)]
    expect(abs(lo[1]) < 0.01, f"{name}: grounded on Y=0; got {lo[1]:.2f}")
    expect(abs(hi[1] - HEIGHT) < 0.01, f"{name}: height {HEIGHT:g} mm; got {hi[1]:.2f}")
    expect(abs(hi[0] - r) < TOL and abs(lo[0] + r) < TOL and abs(hi[2] - r) < TOL and abs(lo[2] + r) < TOL,
           f"{name}: radius {r:g} mm within {TOL:g}; got X {lo[0]:.1f}..{hi[0]:.1f}, Z {lo[2]:.1f}..{hi[2]:.1f}")
    expect(abs(lo[0] + hi[0]) < 0.01 and abs(lo[2] + hi[2]) < 0.01, f"{name}: cable axis through the origin")
    slo, shi = bbox_mm(solids[3].shape)
    expect(abs(shi[1] - HEIGHT) < 0.01 and abs(slo[0] + shi[0]) < 0.01, f"{name}: the cable stub ends at the Cable anchor on the axis")
    # Corner to corner the stub is the gauge's table diameter (the runtime sweep uses half of it as its radius).
    diameter = cable_gauges.diameter_mm(name)
    expect(abs(corner_span(solids[3]) - diameter) < 0.01, f"{name}: stub diameter {corner_span(solids[3]):.2f} mm equals gauge diameter {diameter:g} mm")
    ring_w = min(bbox_mm(solids[2].shape)[1][0] - bbox_mm(solids[2].shape)[0][0], bbox_mm(solids[1].shape)[1][0] - bbox_mm(solids[1].shape)[0][0])
    expect(diameter < ring_w, f"{name}: stub {diameter:g} mm fits inside the ring and collar ({ring_w:.1f} mm)")


def _review(d) -> None:
    cams = [
        {"name": "three_quarter", "pos": [2.6, 1.8, 3.2], "look_at": [0.0, 0.5, 0.0], "fov": 45.0},
        {"name": "side", "pos": [4.5, 0.6, 0.0], "look_at": [0.0, 0.5, 0.0], "fov": 40.0},
        {"name": "top", "pos": [0.0, 4.5, 0.5], "look_at": [0.0, 0.5, 0.0], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    for n in (".gdignore", "cameras.json"):
        note(review / n)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sizes, tris = {}, {}
    for name, r in SIZES.items():
        sol = solids_for(name, r)
        checks(name, r, sol)
        rep = export_solids_glb(sol, d / f"{SLUG}_{name}.glb", f"CableGland{name.title()}")
        expect(rep["triangles"] < BUDGET, f"{name}: {rep['triangles']} triangles; budget under {BUDGET}")
        s = Scene(f"CableGland{name.title()}", script=None)
        s.node("Body", instance=rep["glb"])
        s.node("Cable", type_="Marker3D", props={"transform": Xform(origin=(0.0, HEIGHT / 1000, 0.0))})
        s.write(d / f"{SLUG}_{name}.tscn")
        sizes[name] = {"scene": res(d / f"{SLUG}_{name}.tscn"), "radius_mm": r, "footprint_mm": [2 * r, 2 * r],
                       "triangles": rep["triangles"]}
        tris[name] = rep["triangles"]
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "Heavy cable gland, 1.0 m tall: a flanged concrete collar with a steel clamp ring and an armoured cable stub "
                   "rising from it. Three sizes by flange radius: field 0.57 m, trunk 0.78 m, hub 1.43 m. Static; no script. "
                   "Cable is the stub's end on the axis, (0, 1.0, 0).",
        "tags": ["cable", "gland", "vault", "facility", "concrete", "static"],
        "scene": sizes["trunk"]["scene"],
        "sizes": sizes,
        "footprint_mm": sizes["hub"]["footprint_mm"],
        "stand_out_mm": 0.0,
        "mount": "floor at Y=0, cable axis through the origin; place the size whose radius the program gives",
        "anchor": "Cable (Marker3D) at (0, 1.0, 0), the cable's exit point on the axis",
        "uses": USES,
        "triangles": max(tris.values()),
    })
    return {"slug": SLUG, "triangles": tris}
