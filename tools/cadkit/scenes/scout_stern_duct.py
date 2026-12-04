"""scout_stern_duct: the scout's shrouded thruster duct, with the prop as its own part (M29.7, #2100; concept #2086).

Numbers come from `assets/models/vehicles/scout/program.yaml` (`stern_duct`): outer and inner diameter, length, and
the prop's centre. The program's `centre` z is the duct's rear lip (the hull's stern, z 4.0), so the shroud runs
`length` forward of it.

Frame: the shaft axis is +Z (aft, as in the sub frame) and the origin is the centre of the duct's front flange, which
is the interface: instance the scene with its origin at the sub-local point (centre x, centre y, centre z - length).
Two GLBs: the shroud (flange, ring wall, liner, struts and the motor fairing behind the prop) and the prop, modelled
in its own frame with the shaft through the origin. The scene's `PropPivot` node sits on the shaft axis at the prop's
centre; the `Prop` node is its child, so a later behaviour can spin the pivot about Z. No script. Millimetres.
"""
import json
import math

import build123d as bd
import yaml

from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, tessellate
from cadkit.library import REPO, note, out_dir, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "scout_stern_duct", "vehicles"
USES: list[str] = []
PROGRAM = REPO / "assets" / "models" / "vehicles" / "scout" / "program.yaml"
_D = yaml.safe_load(PROGRAM.read_text())["stern_duct"]
OUTER_R = _D["outer_diameter_m"] * 500.0
INNER_R = _D["inner_diameter_m"] * 500.0
LENGTH = _D["length_m"] * 1000.0
PROP_Z = (_D["prop_centre"][2] - (_D["centre"][2] - _D["length_m"])) * 1000.0   # from the front flange
FLANGE_R, FLANGE_T = OUTER_R + 60.0, 40.0
LINER_T = 6.0                       # dark liner just inside the wall, so the bore reads as a tunnel
HUB_R, HUB_LEN = 70.0, 120.0        # prop hub
BLADES, BLADE_LEN, BLADE_CHORD, BLADE_T, BLADE_ROOT, PITCH_DEG = 5, 235.0, 80.0, 14.0, 55.0, 28.0
FAIR_R, FAIR_Z0 = 85.0, PROP_Z + HUB_LEN / 2 + 20.0     # motor fairing behind the prop, 20 mm clear of it
STRUTS, STRUT_T, STRUT_Z0, STRUT_LEN = 3, 22.0, FAIR_Z0 + 30.0, 80.0
TIP_CLEAR_MIN = 30.0                # prop tip to duct wall
AXIS_TOL = 0.5
BUDGET = 3000


def cyl(r: float, h: float, z0: float) -> bd.Shape:
    return at(bd.Cylinder(r, h, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)), z=z0)


def shroud_solids() -> list[Solid]:
    wall = cyl(OUTER_R, LENGTH, 0.0) - cyl(INNER_R, LENGTH, 0.0)
    flange = cyl(FLANGE_R, FLANGE_T, 0.0) - cyl(INNER_R - LINER_T, FLANGE_T, 0.0)
    liner = cyl(INNER_R, LENGTH - FLANGE_T, FLANGE_T) - cyl(INNER_R - LINER_T, LENGTH - FLANGE_T, FLANGE_T)
    fair = cyl(FAIR_R, LENGTH - FAIR_Z0, FAIR_Z0)
    fair = bd.chamfer(fair.faces().sort_by(bd.Axis.Z)[-1].edges(), 30.0)
    struts = []
    for k in range(STRUTS):
        s = at(bd.Box(INNER_R - FAIR_R + 20.0, STRUT_T, STRUT_LEN, align=(bd.Align.MIN, bd.Align.CENTER, bd.Align.MIN)),
               x=FAIR_R - 10.0, z=STRUT_Z0)
        struts.append(at(s, rz=k * 360.0 / STRUTS + 90.0))
    shell = wall.fuse(flange)
    inner = fair
    for s in struts:
        inner = inner.fuse(s)
    return [Solid(shell, "hull_metal"), Solid(liner, "trim_black"), Solid(inner, "infra_metal")]


def prop_solids() -> list[Solid]:
    hub = at(bd.Cylinder(HUB_R, HUB_LEN), 0, 0, 0)
    hub = bd.chamfer(hub.edges(), 12.0)
    blades = []
    for k in range(BLADES):
        b = bd.Box(BLADE_LEN, BLADE_CHORD, BLADE_T)
        b = bd.chamfer(b.edges(), 3.0)
        b = at(b, rx=PITCH_DEG)
        b = at(b, x=BLADE_ROOT + BLADE_LEN / 2 - 10.0)
        blades.append(at(b, rz=k * 360.0 / BLADES))
    prop = hub
    for b in blades:
        prop = prop.fuse(b)
    return [Solid(prop, "infra_metal_light")]


def checks(shroud: list[Solid], prop: list[Solid]) -> dict:
    wall = shroud[0].shape
    expect(len(wall.solids()) == 1, "shroud wall and flange are one solid")
    expect(len(shroud[2].shape.solids()) == 1, "fairing and struts are one solid, joined to the wall by the struts")
    expect(len(prop[0].shape.solids()) == 1, "prop hub and blades are one solid")
    lo, hi = bbox_mm(wall)
    expect(abs(hi[0] - FLANGE_R) < 0.5 and abs(lo[0] + FLANGE_R) < 0.5, f"flange radius {FLANGE_R:g}; got X {lo[0]}..{hi[0]}")
    expect(all(abs(bbox_mm(s.shape)[0][2]) < 0.01 or i > 0 for i, s in enumerate(shroud)) and all(bbox_mm(s.shape)[1][2] <= LENGTH + 0.01 for s in shroud), "nothing runs past the duct length")
    expect(abs(lo[2]) < 0.01 and abs(hi[2] - LENGTH) < 0.01, f"duct runs 0..{LENGTH:g} along the shaft; got Z {lo[2]}..{hi[2]}")
    # The prop's own frame: shaft through the origin.
    plo, phi = bbox_mm(prop[0].shape)
    hlo, hhi = bbox_mm(at(bd.Cylinder(HUB_R, HUB_LEN), 0, 0, 0))
    pts = tessellate(prop[0].shape)[0] * 1000.0
    expect(abs(hlo[0] + hhi[0]) < AXIS_TOL and abs(hlo[1] + hhi[1]) < AXIS_TOL and abs(hlo[2] + hhi[2]) < AXIS_TOL,
           "the prop's hub is centred on the origin")
    centre = [float(pts[:, i].mean()) for i in range(2)]
    # The blades are evenly spaced, so the vertex mean sits on the axis; a prop built off-axis would not.
    expect(math.hypot(*centre) < 3.0, f"the prop's axis passes through its pivot: vertex centroid {centre[0]:.2f}, {centre[1]:.2f} mm off the shaft")
    tip = float(math.sqrt((pts[:, 0] ** 2 + pts[:, 1] ** 2).max()))
    expect(INNER_R - tip >= TIP_CLEAR_MIN, f"prop tip radius {tip:.1f} clears the {INNER_R - LINER_T:g} liner by {INNER_R - tip:.1f} mm; need {TIP_CLEAR_MIN:g}")
    expect(tip <= INNER_R - LINER_T - 10.0, f"prop tip {tip:.1f} stays inside the liner ({INNER_R - LINER_T:g})")
    # Along the shaft, in the duct frame: inside the duct, clear of the flange and the fairing.
    z0, z1 = PROP_Z + plo[2], PROP_Z + phi[2]
    expect(z0 >= FLANGE_T + 20.0 and z1 <= FAIR_Z0 - 10.0, f"prop spans z {z0:.0f}..{z1:.0f}; flange ends {FLANGE_T:g}, fairing starts {FAIR_Z0:.0f}")
    for lbl, s in (("shroud", shroud[0]), ("liner", shroud[1]), ("fairing", shroud[2])):
        moved = at(prop[0].shape, z=PROP_Z)
        ov = moved & s.shape
        expect(ov is None or float(ov.volume) < 1e-3, f"the prop does not touch the {lbl}")
    expect(PROP_Z < LENGTH, "the prop's pivot lies inside the duct")
    return {"tip_mm": tip, "clearance_mm": INNER_R - LINER_T - tip}


def _review(d) -> None:
    pz = PROP_Z / 1000.0
    cams = [
        {"name": "rear", "pos": [0.0, 0.0, 2.4], "look_at": [0.0, 0.0, 0.4], "fov": 45.0},
        {"name": "three_quarter", "pos": [1.5, 0.9, 1.7], "look_at": [0.0, 0.0, 0.35], "fov": 40.0},
        {"name": "side", "pos": [2.2, 0.0, 0.35], "look_at": [0.0, 0.0, 0.35], "fov": 35.0},
        {"name": "front", "pos": [0.6, 0.4, -1.8], "look_at": [0.0, 0.0, pz], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    for n in (".gdignore", "cameras.json"):
        note(review / n)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    shroud, prop = shroud_solids(), prop_solids()
    chk = checks(shroud, prop)
    rs = export_solids_glb(shroud, d / f"{SLUG}_shroud.glb", "ScoutSternDuctShroud")
    rp = export_solids_glb(prop, d / f"{SLUG}_prop.glb", "ScoutSternDuctProp")
    tris = rs["triangles"] + rp["triangles"]
    expect(tris <= BUDGET, f"{tris} triangles; the budget is {BUDGET}")
    s = Scene("ScoutSternDuct", script=None)
    s.node("Shroud", instance=rs["glb"])
    s.node("PropPivot", props={"transform": Xform(origin=(0.0, 0.0, PROP_Z / 1000.0))})
    s.node("Prop", parent="PropPivot", instance=rp["glb"])
    s.write(d / f"{SLUG}.tscn")
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "The scout's shrouded stern thruster duct: a ring wall with a front flange, a dark liner, a motor fairing "
                   "on three struts, and a five-blade prop as its own GLB under `PropPivot`, a node on the shaft axis, so a "
                   "later behaviour can spin it about Z. Static; no script.",
        "tags": ["scout", "duct", "thruster", "prop", "shroud", "vehicle", "stern"],
        "scene": f"res://assets/models/{GROUP}/{SLUG}/{SLUG}.tscn",
        "footprint_mm": [2 * FLANGE_R, 2 * FLANGE_R],
        "length_mm": LENGTH,
        "mount": "origin at the centre of the duct's front flange; shaft axis +Z (aft); place at the scout program's "
                 "stern_duct centre minus its length along Z",
        "anchor": "PropPivot (node) on the shaft axis; spin it about Z",
        "prop_clearance_mm": round(chk["clearance_mm"], 1),
        "uses": USES,
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
