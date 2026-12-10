"""cable_gland: a heavy cable gland, a vault's entry for an armoured cable. A facility part (docs/asset_process.md, 10.1).

Three named sizes, one scene each, matching the site programs' gland radii: field 0.57 m, trunk 0.78 m, hub 1.43 m. Each is
1.0 m tall. Frame: the gland's centre on the origin (centred on X), floor at Y=0, the cable leaving along +Z. A flanged
concrete collar (the flange radius is the size's radius) is capped by a steel clamp ring. The cable leaves low and level
(#2309): a black armoured cable stub, sized from the cable gauge table (assets/network/cable_gauges.json) for its size,
runs out of the collar's +Z face through a steel bend-stiffener sleeve and ends past the flange. The `Cable` Marker3D is
the stub's tip on its axis, (0, exit height, tip): the cable's exit point, where the cable is clamped level and from
which it eases down to the seabed. A junction turns each gland so +Z points away from its centre. Static; no script.
Parameters in millimetres.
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
COLLAR_H = HEIGHT - RING_H  # collar top; the clamp ring caps it
SLEEVE_FACTOR = 1.6        # sleeve radius over the stub's
SLEEVE_CLEAR = 30.0        # sleeve underside above the flange
SLEEVE_OUT = 150.0         # sleeve end past the flange
STUB_OUT = 150.0           # stub tip past the sleeve
SINK = 0.9                 # how far into the collar the sleeve and stub start, as a fraction of the collar radius
SIDES = 16
BUDGET = 1000
TOL = 0.02 * 1000.0


def up(shape):
    return at(shape, rx=-90.0)


def exit_mm(name: str, r: float) -> tuple[float, float]:
    """The stub tip (the Cable anchor) as (height, distance out along +Z), mm."""
    sleeve_r = SLEEVE_FACTOR * cable_gauges.diameter_mm(name) / 2.0
    return FLANGE_H + SLEEVE_CLEAR + sleeve_r, r + SLEEVE_OUT + STUB_OUT


def solids_for(name: str, r: float) -> list[Solid]:
    collar_r, ring_r = 0.72 * r, 0.62 * r
    stub_r = cable_gauges.diameter_mm(name) / 2.0
    stub_sides = cable_gauges.sides(name)
    sleeve_r = SLEEVE_FACTOR * stub_r
    exit_y, tip = exit_mm(name, r)
    start = SINK * collar_r
    flange = up(prism(SIDES, r, FLANGE_H, rotation_deg=0.0))
    collar = at(up(prism(SIDES, collar_r, COLLAR_H - FLANGE_H, chamfer_top=15.0, rotation_deg=0.0)), y=FLANGE_H)
    ring = at(up(prism(8, ring_r, RING_H, chamfer_top=10.0, rotation_deg=0.0)), y=COLLAR_H)
    sleeve = at(prism(stub_sides, sleeve_r, r + SLEEVE_OUT - start, chamfer_top=0.4 * (sleeve_r - stub_r), rotation_deg=0.0),
                y=exit_y, z=start)
    stub = at(prism(stub_sides, stub_r, tip - start, rotation_deg=0.0), y=exit_y, z=start)
    return [Solid(flange, "concrete_dark"), Solid(collar, "concrete"), Solid(ring, "infra_metal"), Solid(stub, "trim_black"),
            Solid(sleeve, "infra_metal")]


def corner_span(solid: Solid) -> float:
    """Corner-to-corner width of a prism laid along Z: the larger of its X and Y extents."""
    lo, hi = bbox_mm(solid.shape)
    return max(hi[0] - lo[0], hi[1] - lo[1])


def checks(name: str, r: float, solids: list[Solid]) -> None:
    lo = [min(bbox_mm(s.shape)[0][i] for s in solids) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in solids) for i in range(3)]
    exit_y, tip = exit_mm(name, r)
    expect(abs(lo[1]) < 0.01, f"{name}: grounded on Y=0; got {lo[1]:.2f}")
    expect(abs(hi[1] - HEIGHT) < 0.01, f"{name}: height {HEIGHT:g} mm; got {hi[1]:.2f}")
    expect(abs(hi[0] - r) < TOL and abs(lo[0] + r) < TOL and abs(lo[2] + r) < TOL,
           f"{name}: radius {r:g} mm within {TOL:g}; got X {lo[0]:.1f}..{hi[0]:.1f}, Z from {lo[2]:.1f}")
    expect(abs(hi[2] - tip) < 0.01, f"{name}: the stub reaches {tip:g} mm out along +Z; got {hi[2]:.2f}")
    slo, shi = bbox_mm(solids[3].shape)
    expect(abs(shi[2] - tip) < 0.01 and abs(slo[0] + shi[0]) < 0.01 and abs((slo[1] + shi[1]) / 2.0 - exit_y) < 0.01,
           f"{name}: the cable stub ends at the Cable anchor, (0, {exit_y:g}, {tip:g})")
    # Corner to corner the stub is the gauge's table diameter (the runtime sweep uses half of it as its radius).
    diameter = cable_gauges.diameter_mm(name)
    expect(abs(corner_span(solids[3]) - diameter) < 0.01, f"{name}: stub diameter {corner_span(solids[3]):.2f} mm equals gauge diameter {diameter:g} mm")
    vlo, _ = bbox_mm(solids[4].shape)
    expect(vlo[1] > FLANGE_H, f"{name}: the sleeve clears the flange ({vlo[1]:.1f} mm over {FLANGE_H:g})")
    expect(exit_y + corner_span(solids[4]) / 2.0 < COLLAR_H, f"{name}: the sleeve leaves the collar below its top")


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
        exit_y, tip = exit_mm(name, r)
        s.node("Cable", type_="Marker3D", props={"transform": Xform(origin=(0.0, exit_y / 1000, tip / 1000))})
        s.write(d / f"{SLUG}_{name}.tscn")
        sizes[name] = {"scene": res(d / f"{SLUG}_{name}.tscn"), "radius_mm": r, "footprint_mm": [2 * r, 2 * r],
                       "cable_exit_mm": [0.0, round(exit_y, 2), round(tip, 2)], "triangles": rep["triangles"]}
        tris[name] = rep["triangles"]
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "Heavy cable gland, 1.0 m tall: a flanged concrete collar capped by a steel clamp ring, with an armoured cable "
                   "stub leaving low and level along +Z through a steel bend-stiffener sleeve. Three sizes by flange radius: "
                   "field 0.57 m, trunk 0.78 m, hub 1.43 m. Static; no script. Cable is the stub's tip (sizes.*.cable_exit_mm).",
        "tags": ["cable", "gland", "vault", "facility", "concrete", "static"],
        "scene": sizes["trunk"]["scene"],
        "sizes": sizes,
        "footprint_mm": sizes["hub"]["footprint_mm"],
        "stand_out_mm": 0.0,
        "mount": "floor at Y=0, centre on the origin; place the size whose radius the program gives, turned so +Z points away "
                 "from the junction's centre",
        "anchor": "Cable (Marker3D) at the stub's tip, (0, exit height, tip) per size (sizes.*.cable_exit_mm): the cable "
                  "leaves it level along +Z",
        "uses": USES,
        "triangles": max(tris.values()),
    })
    return {"slug": SLUG, "triangles": tris}
