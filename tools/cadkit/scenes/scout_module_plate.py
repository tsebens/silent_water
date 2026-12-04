"""scout_module_plate: the scout's side module interface plate, empty (M29.9, #2102; concept #2086).

A framed square plate on the starboard hull at upper-deck height, with no module fitted. Interface: the plate's back face,
the plane X=0, facing the hull; the frame stands out to +X (starboard). The plate is centred on Y=0 and Z=0 and its
opening is clear all the way through, so a module (or the hull) shows behind it. The square's size and the frame's width
are the `module_plate` section of assets/models/vehicles/scout/program.yaml; the assembly places the plate by that
section's centre. Four small bolt pads sit on the frame's corners, outside the opening. Static; no script. Millimetres.
"""
import json

import yaml

from cadkit.solids import Solid, at, bbox_mm, box, expect, export_solids_glb
from cadkit.library import REPO, note, out_dir, res, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "scout_module_plate", "vehicles"
USES: list[str] = []
PROGRAM = REPO / "assets/models/vehicles/scout/program.yaml"

SIZE, FRAME = 1000.0, 80.0                 # the program's size_m and frame_m (checked)
DEPTH = 60.0                               # the frame's stand-off from the back face
PAD, PAD_T = 36.0, 14.0                    # corner bolt pads, on the frame's face
BUDGET = 300
TOL = 0.05


def program_plate() -> dict:
    return yaml.safe_load(PROGRAM.read_text())["module_plate"]


def solids() -> list[Solid]:
    inner = SIZE - 2 * FRAME
    half = SIZE / 2 - FRAME / 2
    bars = [
        at(box(DEPTH, FRAME, SIZE, base_z=False), x=DEPTH / 2, y=half),
        at(box(DEPTH, FRAME, SIZE, base_z=False), x=DEPTH / 2, y=-half),
        at(box(DEPTH, inner, FRAME, base_z=False), x=DEPTH / 2, z=half),
        at(box(DEPTH, inner, FRAME, base_z=False), x=DEPTH / 2, z=-half),
    ]
    pads = [at(box(PAD_T, PAD, PAD, base_z=False), x=DEPTH + PAD_T / 2, y=sy * half, z=sz * half)
            for sy in (-1, 1) for sz in (-1, 1)]
    return [Solid(b, "hull_metal") for b in bars] + [Solid(p, "trim_black") for p in pads]


def checks(sol: list[Solid]) -> None:
    prog = program_plate()
    expect(abs(prog["size_m"] * 1000 - SIZE) < TOL, f"size {SIZE:g} mm; program says {prog['size_m'] * 1000:g}")
    expect(abs(prog["frame_m"] * 1000 - FRAME) < TOL, f"frame {FRAME:g} mm; program says {prog['frame_m'] * 1000:g}")
    bars, pads = sol[:4], sol[4:]
    lo = [min(bbox_mm(s.shape)[0][i] for s in bars) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in bars) for i in range(3)]
    expect(abs((hi[1] - lo[1]) - SIZE) < TOL and abs((hi[2] - lo[2]) - SIZE) < TOL,
           f"the frame is square, {SIZE:g} mm; got {hi[1] - lo[1]:.2f} by {hi[2] - lo[2]:.2f}")
    expect(abs(lo[1] + hi[1]) < TOL and abs(lo[2] + hi[2]) < TOL, "the plate is centred on Y=0 and Z=0")
    expect(abs(lo[0]) < 0.01, f"the back face is on X=0; got {lo[0]:.2f}")
    for s in sol:
        expect(bbox_mm(s.shape)[0][0] >= -0.01, f"a {s.role} solid reaches behind the back face")
    # The opening is the central square, inside the frame: no solid may reach into it.
    o = SIZE / 2 - FRAME
    for s in sol:
        a, b = bbox_mm(s.shape)
        overlaps = a[1] < o - TOL and b[1] > -o + TOL and a[2] < o - TOL and b[2] > -o + TOL
        expect(not overlaps, f"a {s.role} solid stands in the opening")
    expect(abs(hi[0] - max(bbox_mm(p.shape)[1][0] for p in pads) + PAD_T) < TOL, "the pads stand proud of the frame")


def _review(d) -> None:
    cams = [
        {"name": "three_quarter", "pos": [1.6, 0.9, -1.6], "look_at": [0.0, 0.0, 0.0], "fov": 40.0},
        {"name": "front", "pos": [2.6, 0.0, 0.0], "look_at": [0.0, 0.0, 0.0], "fov": 35.0},
        {"name": "back", "pos": [-2.6, 0.0, 0.0], "look_at": [0.0, 0.0, 0.0], "fov": 35.0},
        {"name": "side", "pos": [0.0, 0.0, -2.6], "look_at": [0.0, 0.0, 0.0], "fov": 35.0},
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
    rep = export_solids_glb(sol, d / f"{SLUG}_body.glb", "ScoutModulePlateBody")
    expect(rep["triangles"] < BUDGET, f"{rep['triangles']} triangles; budget under {BUDGET}")
    s = Scene("ScoutModulePlate", script=None)
    s.node("Body", instance=rep["glb"])
    s.node("Back", type_="Marker3D", props={"transform": Xform(origin=(0.0, 0.0, 0.0))})
    s.write(d / f"{SLUG}.tscn")
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "The scout's side module interface plate: an empty 1 m square frame (80 mm wide, 60 mm deep) with four "
                   "corner bolt pads and a clear opening. Built for starboard, facing +X. Static; no script.",
        "tags": ["scout", "module", "interface", "plate", "frame", "exterior", "static"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [SIZE, SIZE],
        "stand_out_mm": DEPTH + PAD_T,
        "mount": "back face on X=0 against the hull side, frame standing out along +X (starboard); centred on Y and Z",
        "anchor": "Back (Marker3D) at the origin, the centre of the back face",
        "uses": USES,
        "triangles": rep["triangles"],
    })
    return {"slug": SLUG, "triangles": rep["triangles"]}
