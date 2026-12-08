"""scout_roof_insert: the scout's low raised collar with the roof hatch flush in it (no conning tower). A vehicle part (M29.8, #2101).

Frame (mm in the script, metres in the scene): the collar's base ring is the interface. Origin at the base ring's centre, on
the hull's top line; +Y up (out to the sea), the collar's axis is Y. Bow toward -Z, +X starboard, as the scout's frame, so the
scene drops onto the hull at `hatches.roof_hatch` (assets/models/vehicles/scout/program.yaml) with no rotation.

The collar is a 1.3 m drum (`collar_diameter_m`) standing 0.15 m (`collar_height_m`, the program's limit) on the hull. Its top
plate is 72 mm thick with a round hole for the hatch's leaf; underneath it is hollow, with a base ring that carries the
hatch's coaming. The hatch is the placeholder round pressure hatch (panels/pressure_hatch, #2004), instanced upside down: its
mount face is the plate's underside, its leaf sits in the plate's hole with the leaf's top flush with the collar's top, and
the coaming and lamp housing hang in the hollow, and the wheel and dogs reach a little below the base ring into the hull's wall, the way
the hatch is meant to be used (leaf outward, operator inside). The hull shell cuts its own opening for them.
"""
import json
import math
import re

import build123d as bd

from cadkit import library
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, prism
from cadkit.library import entry, note, out_dir, res, scene_path, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "scout_roof_insert", "vehicles"
USES: list[str] = ["pressure_hatch"]
SIDES = 48
BUDGET = 20000

# The program's figures, read from the file below (this is the fallback check that they still match).
D_OUT = 1300.0                    # collar_diameter_m
H = 150.0                         # collar_height_m, the limit
HATCH_DIAMETER = 900.0            # hatches.diameter_m, the hatch's nominal size; the hatch scene's coaming is 880

# The collar, in its build frame (Z up from the base; mapped to Y up on export).
WALL_IN_D = 1220.0                # inside the drum wall, 40 mm wall
BASE_T = 8.0                      # base ring thickness
BASE_HOLE_D = 700.0               # through the base ring: the hatch's clear opening
FACE_Z = 78.0                     # the hatch's mount face (the plate's underside): its leaf then tops out at H
PLATE_HOLE_D = 784.0              # the leaf (780) with a 2 mm gap
GROOVE_D0, GROOVE_D1, GROOVE_DEPTH = 1100.0, 1140.0, 6.0   # a dark ring set flush in the top plate
CHAMFER = 8.0
HULL_WALL_MM = 100.0              # envelope.wall_m: the hatch's wheel side reaches through it


def _rad(flat_to_flat: float) -> float:
    return flat_to_flat / 2 / math.cos(math.pi / SIDES)


def _disc(d: float, z0: float, z1: float) -> bd.Shape:
    return at(prism(SIDES, _rad(d), z1 - z0), z=z0)


def program() -> dict[str, float]:
    """The hatch figures from the scout program (metres), read as the Godot test reads them."""
    p = library.REPO / "assets/models/vehicles/scout/program.yaml"
    out: dict[str, float] = {}
    section = ""
    for raw in p.read_text().splitlines():
        line = raw.split("#")[0].rstrip()
        if not line.strip():
            continue
        if not line.startswith(" "):
            section = line.rstrip(":")
            continue
        m = re.match(r"\s+(\w+):\s*(-?[0-9.]+)\s*$", line)
        if m and section == "hatches":
            out[m.group(1)] = float(m.group(2))
    return out


def solids() -> list[Solid]:
    prog = program()
    expect(abs(prog["collar_diameter_m"] * 1000 - D_OUT) < 0.01, f"collar diameter {D_OUT:g} mm differs from the program's {prog['collar_diameter_m']:g} m")
    expect(abs(prog["diameter_m"] * 1000 - HATCH_DIAMETER) < 0.01, "hatch diameter differs from the program")
    drum = _disc(D_OUT, 0.0, H)
    drum = bd.chamfer(drum.faces().sort_by(bd.Axis.Z)[-1].edges(), CHAMFER)
    drum = drum - _disc(WALL_IN_D, BASE_T, FACE_Z) - _disc(PLATE_HOLE_D, FACE_Z - 1.0, H + 1.0) - _disc(BASE_HOLE_D, -1.0, BASE_T + 1.0)
    groove = _disc(GROOVE_D1, H - GROOVE_DEPTH, H + 1.0) - _disc(GROOVE_D0, H - GROOVE_DEPTH - 1.0, H + 2.0)
    drum = drum - groove
    inlay = _disc(GROOVE_D1, H - GROOVE_DEPTH, H) - _disc(GROOVE_D0, H - GROOVE_DEPTH - 1.0, H + 1.0)
    out = [Solid(at(drum, rx=-90), "hull_metal"), Solid(at(inlay, rx=-90), "trim_black")]
    lo = [min(bbox_mm(s.shape)[0][i] for s in out) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in out) for i in range(3)]
    limit = prog["collar_height_m"] * 1000
    expect(hi[1] <= limit + 0.01, f"the collar stands {hi[1]:.2f} mm; the program's limit is {limit:g}")
    expect(abs(lo[1]) < 0.01, f"the base ring sits on Y=0; lowest point Y={lo[1]:.2f}")
    expect(hi[0] - lo[0] <= prog["collar_diameter_m"] * 1000 + 0.01 and hi[2] - lo[2] <= prog["collar_diameter_m"] * 1000 + 0.01,
           f"the collar spans {hi[0] - lo[0]:.1f} mm; the program says {prog['collar_diameter_m'] * 1000:g}")
    expect(len(out[0].shape.solids()) == 1, "the collar is one solid")
    return out


def hatch_extent_checks() -> dict:
    """The hatch's own figures from its catalogue entry: it must fit the collar."""
    e = entry("pressure_hatch")
    fx = e["checks"]["frame_x_mm"]
    reach = max(abs(fx[0]), abs(fx[1]))
    expect(reach + 20.0 <= WALL_IN_D / 2, f"the hatch frame reaches {reach:.0f} mm from its axis; the collar's inside radius is {WALL_IN_D / 2:g}")
    below = e["stand_out_mm"] - FACE_Z                  # the wheel and dogs reach below the base ring, through the hull's wall
    expect(below <= HULL_WALL_MM + 0.01, f"the hatch reaches {below:.1f} mm below the base ring; the hull wall is {HULL_WALL_MM:g}")
    expect(PLATE_HOLE_D >= 780.0 + 0.01, "the leaf (780 mm) fits its hole")
    return {"frame_reach_mm": reach, "below_base_mm": round(max(below, 0.0), 1)}


def _review(d) -> None:
    c = [0.0, 0.08, 0.0]
    cams = [
        {"name": "three_quarter", "pos": [1.9, 1.1, 1.9], "look_at": c, "fov": 40.0},
        {"name": "top", "pos": [0.0, 2.8, 0.01], "look_at": c, "fov": 40.0},
        {"name": "side", "pos": [2.6, 0.2, 0.0], "look_at": c, "fov": 40.0},
        {"name": "below", "pos": [1.4, -1.2, 1.4], "look_at": c, "fov": 45.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    for n in (".gdignore", "cameras.json"):
        note(review / n)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    body = solids()
    figs = hatch_extent_checks()
    rep = export_solids_glb(body, d / f"{SLUG}_body.glb", "ScoutRoofInsertBody")
    tris = rep["triangles"] + entry("pressure_hatch")["triangles"]
    expect(tris <= BUDGET, f"{tris} triangles; vehicles budget {BUDGET}")
    s = Scene("ScoutRoofInsert", script=None)
    s.node("Collar", instance=rep["glb"])
    # The hatch upside down: its +Z (the operator's side) points down, its leaf swings up. Hinge side toward +Z (aft).
    s.node("RoofHatch", instance=scene_path("pressure_hatch"),
           props={"transform": Xform.frame((1.0, 0.0, 0.0), (0.0, 0.0, 1.0), (0.0, -1.0, 0.0), (0.0, FACE_Z / 1000, 0.0))})
    s.write(d / f"{SLUG}.tscn")
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "The scout's roof insert: a low raised cylindrical collar (1.3 m across, 0.15 m high, no conning tower) with the "
                   "placeholder round pressure hatch (pressure_hatch, #2004) flush in it, upside down: leaf out, wheel inside. "
                   "Static; no script besides the hatch's own. Base ring on Y=0, axis Y.",
        "tags": ["scout", "vehicle", "hatch", "roof", "collar", "exterior"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [D_OUT, D_OUT],
        "stand_out_mm": H,
        "mount": "base ring centred on the origin on the hull's top line (Y=0), axis +Y; place at hatches.roof_hatch in the scout program",
        "uses": ["pressure_hatch"],
        "triangles": tris,
        "checks": {"height_mm": H, "limit_mm": H, **figs},
    })
    return {"slug": SLUG, "triangles": tris}
