"""scout_light_fixture: one LED work light for the scout (M29.11, #2104; concept #2086).

A small round housing with a recessed lens (`lamp_work`). Interface: the base plane, Z=0; the fixture lies at Z >= 0 and
the lens faces out of the base along +Z. The assembly instances it at each light position of the `lights` section of
assets/models/vehicles/scout/program.yaml, one node per light, turned so +Z points out of the hull. Its diameter and depth
are the program's `light_fixture` section. Static; no script. Parameters in millimetres.
"""
import json

import yaml

from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, prism
from cadkit.library import REPO, note, out_dir, res, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "scout_light_fixture", "vehicles"
USES: list[str] = []
PROGRAM = REPO / "assets/models/vehicles/scout/program.yaml"

SIDES = 16
HOUSING_R, HOUSING_H, HOUSING_CHAMFER = 80.0, 40.0, 6.0   # diameter and depth are the program's (checked)
RECESS_R, RECESS_D = 58.0, 10.0
LENS_R, LENS_Z0, LENS_Z1 = 56.0, 34.0, 38.0               # the lens sits recessed below the housing rim
BUDGET = 600
TOL = 0.05


def program_light() -> dict:
    return yaml.safe_load(PROGRAM.read_text())["light_fixture"]


def solids() -> list[Solid]:
    housing = prism(SIDES, HOUSING_R, HOUSING_H, chamfer_top=HOUSING_CHAMFER, rotation_deg=0.0)
    housing = housing - at(prism(SIDES, RECESS_R, RECESS_D + 1.0, rotation_deg=0.0), z=HOUSING_H - RECESS_D)
    lens = at(prism(SIDES, LENS_R, LENS_Z1 - LENS_Z0, rotation_deg=0.0), z=LENS_Z0)
    return [Solid(housing, "hull_metal"), Solid(lens, "lamp_work")]


def checks(sol: list[Solid]) -> None:
    prog = program_light()
    lo = [min(bbox_mm(s.shape)[0][i] for s in sol) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in sol) for i in range(3)]
    for s in sol:
        z0 = bbox_mm(s.shape)[0][2]
        expect(z0 >= -0.01, f"a {s.role} solid reaches {z0:.2f} mm behind the base plane (Z=0)")
    expect(abs(lo[2]) < 0.01, f"the housing sits on the base plane; got {lo[2]:.2f}")
    d_m, dep = prog["diameter_m"] * 1000, prog["depth_m"] * 1000
    expect(hi[2] <= dep + TOL, f"the fixture is {hi[2]:.2f} mm deep; the program's envelope is {dep:g}")
    expect(max(hi[0] - lo[0], hi[1] - lo[1]) <= d_m + TOL, f"the fixture is wider than the program's {d_m:g} mm")
    expect(abs((hi[0] + lo[0])) < TOL and abs(hi[1] + lo[1]) < TOL, "centred on the light axis (X=0, Y=0)")
    llo, lhi = bbox_mm(sol[1].shape)
    expect(lhi[2] > llo[2] and lhi[2] > HOUSING_H - RECESS_D, "the lens face is out of the recess, facing +Z, away from the base")
    expect(lhi[2] <= HOUSING_H + 0.01, "the lens does not stand proud of the housing rim")
    expect(LENS_R < RECESS_R and LENS_Z0 > HOUSING_H - RECESS_D - 0.01 - 6.0, "the lens sits inside the recess")


def _review(d) -> None:
    cams = [
        {"name": "three_quarter", "pos": [0.25, 0.15, 0.3], "look_at": [0.0, 0.0, 0.02], "fov": 35.0},
        {"name": "front", "pos": [0.0, 0.0, 0.5], "look_at": [0.0, 0.0, 0.0], "fov": 30.0},
        {"name": "side", "pos": [0.5, 0.0, 0.03], "look_at": [0.0, 0.0, 0.03], "fov": 30.0},
        {"name": "top", "pos": [0.0, 0.5, 0.03], "look_at": [0.0, 0.0, 0.03], "fov": 30.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    for n in (".gdignore", "cameras.json"):
        note(review / n)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sol = solids()
    checks(sol)
    rep = export_solids_glb(sol, d / f"{SLUG}_body.glb", "ScoutLightFixtureBody")
    expect(rep["triangles"] < BUDGET, f"{rep['triangles']} triangles; budget under {BUDGET}")
    s = Scene("ScoutLightFixture", script=None)
    s.node("Body", instance=rep["glb"])
    s.node("Base", type_="Marker3D", props={"transform": Xform(origin=(0.0, 0.0, 0.0))})
    s.write(d / f"{SLUG}.tscn")
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "One scout LED work light: a 0.16 m round housing, 0.04 m deep, with a recessed lamp_work lens. Base plane at "
                   "Z=0, lens facing +Z out of the base; instance once per light position and turn +Z to point out of the hull. "
                   "Static; no script.",
        "tags": ["scout", "light", "lamp", "exterior", "static"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [2 * HOUSING_R, 2 * HOUSING_R],
        "stand_out_mm": HOUSING_H,
        "mount": "base plane at Z=0 against the hull; the housing rises along +Z and the lens faces +Z",
        "anchor": "Base (Marker3D) at the origin, the centre of the base plane",
        "uses": USES,
        "triangles": rep["triangles"],
    })
    return {"slug": SLUG, "triangles": rep["triangles"]}
