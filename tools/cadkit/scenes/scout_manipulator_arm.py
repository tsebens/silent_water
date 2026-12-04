"""scout_manipulator_arm: the scout's folded manipulator arm, stowed under the chin (M29.10, #2103; concept #2086).

A placeholder arm, static: a base on a flange plate, a first segment running forward, an elbow, a second segment folded
back along the first, and a two-finger claw at the wrist. Interface: the base flange, the plane Z=0, facing aft toward
the mount; the arm reaches forward along -Z (the `arm_mount` axis of assets/models/vehicles/scout/program.yaml), so
everything lies at Z <= 0, centred on X=0. Y is up; the folded arm hangs below the segment line by the second segment's
offset. The arm's length and depth are checked against the program: mounted at `arm_mount`, it stays aft of the bow tip and
above the keel's lowest point. Static; no script. Parameters in millimetres.
"""
import json

import yaml

from cadkit.solids import Solid, at, bbox_mm, box, expect, export_solids_glb, prism
from cadkit.library import REPO, note, out_dir, res, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "scout_manipulator_arm", "vehicles"
USES: list[str] = []
PROGRAM = REPO / "assets/models/vehicles/scout/program.yaml"

SIDES = 12
FLANGE_R, FLANGE_T = 95.0, 20.0
BASE_R, BASE_L = 65.0, 70.0                 # the shoulder housing, behind which the flange sits
SEG1_W, SEG1_H, SEG1_END = 64.0, 64.0, 540.0     # first segment: from the base to the elbow (distance from Z=0)
FOLD_DY = -95.0                             # the second segment lies this far below the first (folded back)
SEG2_W, SEG2_H, SEG2_END = 52.0, 52.0, 150.0     # second segment: from the elbow back to the wrist
ELBOW_R, ELBOW_W = 52.0, 100.0
WRIST_R = 34.0
FINGER_W, FINGER_H, FINGER_L, FINGER_GAP = 20.0, 36.0, 140.0, 24.0
BUDGET = 2000
TOL = 0.05


def program() -> dict:
    return yaml.safe_load(PROGRAM.read_text())


def along_x(shape):
    """A shape built along +Z, turned to run along +X."""
    return at(shape, ry=90.0)


def solids() -> list[Solid]:
    flange = at(prism(SIDES, FLANGE_R, FLANGE_T, rotation_deg=0.0), z=-FLANGE_T)
    base = at(prism(SIDES, BASE_R, BASE_L, chamfer_top=10.0, rotation_deg=0.0), z=-FLANGE_T - BASE_L)
    seg1 = at(box(SEG1_W, SEG1_H, SEG1_END - 90.0, chamfer_mm=6.0, base_z=False), z=-(90.0 + SEG1_END) / 2)
    elbow = at(along_x(prism(SIDES, ELBOW_R, ELBOW_W, rotation_deg=0.0)), x=-ELBOW_W / 2, y=FOLD_DY / 2, z=-(SEG1_END - 20.0))
    seg2_len = SEG1_END - 20.0 - SEG2_END
    seg2 = at(box(SEG2_W, SEG2_H, seg2_len, chamfer_mm=6.0, base_z=False), y=FOLD_DY, z=-(SEG1_END - 20.0 + SEG2_END) / 2)
    wrist = at(prism(SIDES, WRIST_R, 40.0, rotation_deg=0.0), y=FOLD_DY, z=-SEG2_END - 40.0)
    fx = FINGER_GAP / 2 + FINGER_W / 2
    fingers = [at(box(FINGER_W, FINGER_H, FINGER_L, base_z=False), x=sx * fx, y=FOLD_DY, z=-SEG2_END - 40.0 - FINGER_L / 2)
               for sx in (-1.0, 1.0)]
    return ([Solid(flange, "hull_metal"), Solid(base, "hull_metal"), Solid(seg1, "hull_metal"),
             Solid(seg2, "hull_metal"), Solid(elbow, "trim_black"), Solid(wrist, "trim_black")]
            + [Solid(f, "trim_black") for f in fingers])


def checks(sol: list[Solid]) -> None:
    prog = program()
    mount = prog["arm_mount"]
    env = prog["envelope"]
    lo = [min(bbox_mm(s.shape)[0][i] for s in sol) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in sol) for i in range(3)]
    expect(abs(mount["axis"][2] + 1.0) < 1e-9, f"the arm mount points forward (-Z); program says {mount['axis']}")
    expect(abs(hi[2]) < 0.01, f"the flange plane is Z=0; the arm reaches {hi[2]:.2f} mm aft of it")
    expect(abs(bbox_mm(sol[0].shape)[1][2]) < 0.01, "the flange's back face is on Z=0")
    expect(abs(lo[0] + hi[0]) < TOL, f"the arm is centred on X=0; got {lo[0]:.2f}..{hi[0]:.2f}")
    # Mounted at arm_mount: forward of the mount, the arm must stay aft of the bow tip and above the keel's lowest point.
    mx, my, mz = mount["position"]
    bow_z = -env["length_m"] / 2
    expect(mz + lo[2] / 1000 > bow_z, f"folded arm reaches z {mz + lo[2] / 1000:.2f} m, past the bow tip {bow_z:g}")
    expect(my + lo[1] / 1000 > env["belly_y_m"], f"folded arm hangs to y {my + lo[1] / 1000:.2f} m, below the keel {env['belly_y_m']}")
    expect(abs(mx) + hi[0] / 1000 < env["width_m"] / 2, "the arm sits inside the hull's width")
    expect(-lo[2] < 1000.0, f"folded, the arm is under 1 m long; got {-lo[2]:.0f} mm")
    expect(hi[1] - lo[1] < 500.0 and hi[0] - lo[0] < 400.0, f"folded arm is {hi[0] - lo[0]:.0f} x {hi[1] - lo[1]:.0f} mm; stays compact")
    # One piece: the second segment overlaps the elbow, the first segment reaches into the base and the elbow.
    s1, s2, el = (bbox_mm(sol[i].shape) for i in (2, 3, 4))
    expect(s1[0][2] < bbox_mm(sol[1].shape)[1][2] and s1[0][2] <= el[1][2] and s1[1][1] >= el[0][1],
           "the first segment meets the base and the elbow")
    expect(s2[0][2] <= el[1][2] and s2[1][2] >= -SEG2_END - 1.0, "the second segment meets the elbow and runs to the wrist")


def _review(d) -> None:
    cy = FOLD_DY / 2 / 1000.0
    cz = -0.3
    cams = [
        {"name": "three_quarter", "pos": [0.9, 0.5, 0.4], "look_at": [0.0, cy, cz], "fov": 40.0},
        {"name": "side", "pos": [1.6, cy, cz], "look_at": [0.0, cy, cz], "fov": 30.0},
        {"name": "front", "pos": [0.0, cy, -1.6], "look_at": [0.0, cy, cz], "fov": 30.0},
        {"name": "top", "pos": [0.0, 1.6, cz], "look_at": [0.0, cy, cz], "fov": 30.0},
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
    rep = export_solids_glb(sol, d / f"{SLUG}_body.glb", "ScoutManipulatorArmBody")
    expect(rep["triangles"] < BUDGET, f"{rep['triangles']} triangles; budget under {BUDGET}")
    s = Scene("ScoutManipulatorArm", script=None)
    s.node("Body", instance=rep["glb"])
    s.node("Flange", type_="Marker3D", props={"transform": Xform(origin=(0.0, 0.0, 0.0))})
    s.write(d / f"{SLUG}.tscn")
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "The scout's folded manipulator arm, a static placeholder stowed under the chin: base on a flange plate, "
                   "two segments folded back on each other, a two-finger claw. About 0.6 m long folded. Static; no script.",
        "tags": ["scout", "manipulator", "arm", "claw", "exterior", "static"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [2 * FLANGE_R, SEG1_END + 60.0],
        "stand_out_mm": SEG1_END + ELBOW_R,
        "mount": "flange plane at Z=0 on the hull side; the folded arm reaches forward along -Z (the program's arm_mount axis)",
        "anchor": "Flange (Marker3D) at the origin",
        "uses": USES,
        "triangles": rep["triangles"],
    })
    return {"slug": SLUG, "triangles": rep["triangles"]}
