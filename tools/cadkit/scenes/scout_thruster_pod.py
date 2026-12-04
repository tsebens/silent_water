"""scout_thruster_pod: the scout's small side thruster pod, built for the starboard side (M29.6, #2099; concept #2086).

A ducted pod (a shroud with a motor hub and a cross of stators) on a short stub that ends in a flange plate. Interface:
the stub's flange plane, X=0, facing the hull; everything lies at X >= 0 and reaches outward to +X (starboard). The duct's
axis runs fore and aft along Z, centred on Z=0 and Y=0, so the thrust is along the hull. The port pod is this scene
mirrored (scale X by -1) by the assembly. The duct's length and outer diameter are the `pods` section of
assets/models/vehicles/scout/program.yaml; the flange sits (pod x minus the centre's offset) from the centreline, which
the assembly reads from `Centre`. Static; no script. Parameters in millimetres. The prop is not modelled.
"""
import json

import yaml

from cadkit.solids import Solid, at, bbox_mm, box, expect, export_solids_glb, prism
from cadkit.library import REPO, note, out_dir, res, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "scout_thruster_pod", "vehicles"
USES: list[str] = []
PROGRAM = REPO / "assets/models/vehicles/scout/program.yaml"

SIDES = 24
DUCT_R_OUT, DUCT_R_IN = 200.0, 160.0       # outer radius is half the program's diameter (checked)
DUCT_L = 800.0                             # the program's pod length (checked)
STUB_L = 150.0                             # flange plane to the duct's nearest wall
STUB_R = 70.0
FLANGE_R, FLANGE_T = 130.0, 20.0
HUB_R, HUB_L = 55.0, 520.0
STATOR_T, STATOR_L = 24.0, 70.0
CENTRE_X = STUB_L + DUCT_R_OUT             # the duct's axis, from the flange plane
BUDGET = 3000
TOL = 0.05



def along_x(shape):
    """A shape built along +Z, turned to run along +X."""
    return at(shape, ry=90.0)


def program_pod() -> dict:
    return yaml.safe_load(PROGRAM.read_text())["pods"]


def solids() -> list[Solid]:
    duct = prism(SIDES, DUCT_R_OUT, DUCT_L, rotation_deg=0.0) - prism(SIDES, DUCT_R_IN, DUCT_L, rotation_deg=0.0)
    duct = at(duct, x=CENTRE_X, z=-DUCT_L / 2)
    hub = at(prism(SIDES, HUB_R, HUB_L, chamfer_top=20.0, rotation_deg=0.0), x=CENTRE_X, z=-HUB_L / 2)
    span = 2 * DUCT_R_IN
    stators = [at(box(span, STATOR_T, STATOR_L, base_z=False), x=CENTRE_X, rz=a) for a in (0.0, 90.0)]
    stub = at(along_x(prism(12, STUB_R, STUB_L + 30.0, rotation_deg=0.0)))
    flange = at(along_x(prism(12, FLANGE_R, FLANGE_T, rotation_deg=0.0)))
    return [Solid(duct, "hull_metal"), Solid(flange, "hull_metal"), Solid(stub, "hull_metal"),
            Solid(hub, "trim_black")] + [Solid(s, "trim_black") for s in stators]


def checks(sol: list[Solid]) -> None:
    pod = program_pod()
    lo = [min(bbox_mm(s.shape)[0][i] for s in sol) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in sol) for i in range(3)]
    for s in sol:
        x0 = bbox_mm(s.shape)[0][0]
        expect(x0 >= -0.01, f"a {s.role} solid reaches {x0:.2f} mm behind the flange plane (X=0)")
    expect(abs(lo[0]) < 0.01, f"the flange sits on X=0; got {lo[0]:.2f}")
    dlo, dhi = bbox_mm(sol[0].shape)
    length, diam_y, diam_x = dhi[2] - dlo[2], dhi[1] - dlo[1], dhi[0] - dlo[0]
    expect(abs(length - pod["length_m"] * 1000) < TOL, f"duct length {length:.2f} mm; program says {pod['length_m'] * 1000:g}")
    expect(abs(diam_y - pod["diameter_m"] * 1000) < TOL and abs(diam_x - pod["diameter_m"] * 1000) < TOL,
           f"duct diameter {diam_x:.2f} x {diam_y:.2f} mm; program says {pod['diameter_m'] * 1000:g}")
    expect(abs(dlo[2] + dhi[2]) < TOL and abs(dlo[1] + dhi[1]) < TOL, "the duct is centred on Z=0 and Y=0")
    expect(abs(hi[2] - pod["length_m"] * 500) < TOL and abs(lo[2] + pod["length_m"] * 500) < TOL,
           f"the pod's extent along Z is the program's length; got {lo[2]:.2f}..{hi[2]:.2f}")
    expect(abs(hi[1] - pod["diameter_m"] * 500) < TOL and abs(lo[1] + pod["diameter_m"] * 500) < TOL,
           f"the pod's height is the program's diameter; got {lo[1]:.2f}..{hi[1]:.2f}")
    expect(abs(hi[0] - (STUB_L + 2 * DUCT_R_OUT)) < TOL, f"the pod reaches out to {STUB_L + 2 * DUCT_R_OUT:g} mm; got {hi[0]:.2f}")
    sx = bbox_mm(sol[2].shape)
    expect(sx[1][0] > STUB_L + 5.0 and sx[1][0] <= STUB_L + DUCT_R_OUT, "the stub reaches into the duct wall, so the pod is one piece")
    expect(DUCT_R_IN > HUB_R + STATOR_L / 2, "the hub clears the duct's bore")


def _review(d) -> None:
    c = CENTRE_X / 1000.0
    cams = [
        {"name": "three_quarter", "pos": [c + 1.6, 0.8, -1.8], "look_at": [c, 0.0, 0.0], "fov": 40.0},
        {"name": "side", "pos": [c + 2.6, 0.0, 0.0], "look_at": [c, 0.0, 0.0], "fov": 35.0},
        {"name": "front", "pos": [c, 0.0, -2.6], "look_at": [c, 0.0, 0.0], "fov": 35.0},
        {"name": "top", "pos": [c, 2.6, 0.0], "look_at": [c, 0.0, 0.0], "fov": 35.0},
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
    rep = export_solids_glb(sol, d / f"{SLUG}_body.glb", "ScoutThrusterPodBody")
    expect(rep["triangles"] < BUDGET, f"{rep['triangles']} triangles; budget under {BUDGET}")
    s = Scene("ScoutThrusterPod", script=None)
    s.node("Body", instance=rep["glb"])
    s.node("Flange", type_="Marker3D", props={"transform": Xform(origin=(0.0, 0.0, 0.0))})
    s.node("Centre", type_="Marker3D", props={"transform": Xform(origin=(CENTRE_X / 1000.0, 0.0, 0.0))})
    s.write(d / f"{SLUG}.tscn")
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "The scout's small side thruster pod: a 0.8 m by 0.4 m ducted pod (shroud, hub, two stators) on a short stub "
                   "ending in a flange plate. Built for starboard; mirror it (scale X by -1) for port. Static; no script. "
                   "Centre is the duct's axis, 0.35 m out from the flange.",
        "tags": ["scout", "thruster", "pod", "duct", "exterior", "static"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [2 * DUCT_R_OUT + STUB_L, DUCT_L],
        "stand_out_mm": STUB_L + 2 * DUCT_R_OUT,
        "mount": "flange plane at X=0 on the hull side, stub and pod reaching out along +X (starboard); axis fore and aft along Z",
        "anchor": "Flange (Marker3D) at the origin; Centre (Marker3D) at (0.35, 0, 0), the duct's axis",
        "uses": USES,
        "triangles": rep["triangles"],
    })
    return {"slug": SLUG, "triangles": rep["triangles"]}
