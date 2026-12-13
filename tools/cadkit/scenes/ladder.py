"""ladder: the one wall ladder, for every structure and vehicle. A facility part (#2382).

A ladder's height varies per instance, so the scene is not one mesh: it is a one-rung **section** (two rail lengths and
a rung, one pitch tall) that the `Ladder` script (src/interact/ladder.gd) repeats to the instance's `rungs`, with a
rail-only section for rails above the top landing, a wall **bracket** (two standoffs with wall pads) at the bottom and
top rungs and every fourth between, and a rail **cap** at each end. The script also sizes the collision box and the
`ClimbTransit` under `Climb`. Rung spacing is fixed here, once: the pitch, the first rung's height and the climber's
line are written onto the scene, and a climb animation takes its stride from them.

Frame (mm in the script, metres in the scene): the wall on Z=0, the ladder standing out along +Z, its foot on Y=0,
centred on X. Sizes: 0.4 m wide over the rails and 0.205 m out from the wall, so it fits the 0.4 x 0.35 m footprint the
sub's program keeps for a ladder; 0.34 m clear between the rails; rungs every 0.3 m, the bottom one 0.15 m up; at least
0.15 m of toe room behind a rung.

The look (Tristan 2026-12-13, #2406): a climber's face is at the rungs, so every part is on the baked route (a filleted
high-poly baked onto the game mesh, docs/asset_process.md 8.4) and the rungs and sockets are round (ROUND_SIDES
segments, smooth). Rungs are bare worn steel all over (`infra_metal_light`, the look `bare_steel`); the orange
(`control_interface`: something a player uses, the look `orange_paint`) is a socket at each end of a rung, where it
anchors into the rail; rails, brackets and caps are grey paint wearing to steel at the edges (`infra_metal`, the look
`painted_steel`).
"""
import json
import math

import build123d as bd

from cadkit import bake as bake_stage, blender_bake
from cadkit.solids import Solid, at, bbox_mm, box, expect, export_solids_glb
from cadkit.library import note, out_dir, res, write_entry
from cadkit.tscn import Scene

SLUG, GROUP = "ladder", "facility_parts"
USES: list[str] = []
BUDGET = 2600                        # this ladder's own budget at DEFAULT_RUNGS: round rungs and bevelled rails, seen from a hand's reach (#2406)

PITCH = 300.0                        # rung to rung
RAIL_W, RAIL_D = 30.0, 50.0          # a flat bar, its wide side along Z
RAIL_X = 185.0                       # each rail's centre from the centreline
RAIL_Z = 155.0                       # the rails' back face from the wall
RUNG_R = 16.0
ROUND_SIDES = 16                     # segments round a rung or a socket in the game mesh
ROUND_TOL_MM, ROUND_ANG = 5.0, 4 * math.pi / ROUND_SIDES   # the tessellation that gives ROUND_SIDES segments
FILLET, CAP_FILLET = 4.0, 1.0        # the high-poly's edge radius; a cap is already chamfered
RAIL_BEVEL = 4.0                     # the game mesh's rails are chamfered along their length to match
HI_OVERRUN = 40.0                    # the high-poly's rails run past the section's ends, so no rounded end bakes into a joint
# The bake smooths the game mesh only across edges flatter than this, so a rail's bevels stay hard: smoothed, each end of
# a rail gets a different normal (the corner triangles differ) and the sections show a step where they butt.
BAKE_ARGS = ["--smooth-angle", "40"]
LOOKS = {"infra_metal": "painted_steel", "infra_metal_light": "bare_steel"}   # the sockets take their role's own look
SOCKET_R, SOCKET_L = 24.0, 28.0      # the orange socket a rung end sits in, against the rail's inner face
PAD_W, PAD_H, PAD_T = 60.0, 110.0, 12.0   # a bracket's wall pad, set inward so it stays within the rails' width
ARM_H = 40.0                         # a bracket arm's height
CAP_T = 12.0                         # a cap is a plate the rail's own section
CLIMB_LINE = 500.0                   # the climber's centre from the wall
BRACKET_EVERY = 4
DEFAULT_RUNGS = 8
TOE_ROOM = 150.0                     # least clear depth behind a rung
FOOTPRINT = (400.0, 350.0)           # the sub program's ladder footprint (sub_interior/program.yaml, tower_ladder)


def rails(overrun: float = 0.0, bevel: float = 0.0) -> list:
    """The two rail lengths of a section. `bevel` chamfers the long edges only (the game mesh, so the baked rounding has
    a face to sit on); the ends stay square so sections butt."""
    bar = box(RAIL_W, PITCH + 2 * overrun, RAIL_D)
    if bevel > 0:
        bar = bd.chamfer(bar.edges().filter_by(bd.Axis.Y), bevel)
    return [at(bar, x=sx * RAIL_X, y=PITCH / 2, z=RAIL_Z) for sx in (-1, 1)]


def _bar(radius: float, length: float, x0: float):
    """A round bar along X from x0, on the rungs' line."""
    low = (bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)
    return at(bd.Cylinder(radius, length, align=low), x=x0, y=PITCH / 2, z=RAIL_Z + RAIL_D / 2, ry=90.0)


def rung():
    length = 2 * RAIL_X - RAIL_W
    return _bar(RUNG_R, length, -length / 2)


def sockets() -> list:
    """A collar round each end of the rung, against the rail it anchors into."""
    inner = RAIL_X - RAIL_W / 2
    return [_bar(SOCKET_R, SOCKET_L, x0) for x0 in (-inner, inner - SOCKET_L)]


def bracket() -> list:
    """Two standoffs from the wall to the rails, at the origin's height, each on a wall pad."""
    out = []
    for sx in (-1, 1):
        out.append(at(box(RAIL_W, ARM_H, RAIL_Z - PAD_T), x=sx * RAIL_X, z=PAD_T))
        out.append(at(box(PAD_W, PAD_H, PAD_T), x=sx * (RAIL_X + RAIL_W / 2 - PAD_W / 2)))
    return out


def cap() -> list:
    """A cap on each rail's top end, from Y=0 up."""
    return [at(box(RAIL_W, CAP_T, RAIL_D, chamfer_mm=3.0), x=sx * RAIL_X, y=CAP_T / 2, z=RAIL_Z)
            for sx in (-1, 1)]


def extent(shapes: list) -> tuple[list[float], list[float]]:
    return ([min(bbox_mm(s)[0][i] for s in shapes) for i in range(3)], [max(bbox_mm(s)[1][i] for s in shapes) for i in range(3)])


def checks() -> None:
    lo, hi = extent(rails() + [rung()])
    expect(abs(lo[1]) < 0.01 and abs(hi[1] - PITCH) < 0.01, f"a section is one pitch tall, from Y=0; got {lo[1]:.2f}..{hi[1]:.2f}")
    expect(abs(lo[0] + hi[0]) < 0.01, "a section is centred on X")
    width, out = hi[0] - lo[0], hi[2]
    expect(width <= FOOTPRINT[0] + 0.01 and out <= FOOTPRINT[1], f"the ladder is {width:.0f} mm wide and {out:.0f} mm out; the sub's footprint is {FOOTPRINT}")
    rlo, rhi = bbox_mm(rung())
    expect(abs((rlo[1] + rhi[1]) / 2 - PITCH / 2) < 0.01, "the rung is at mid-pitch, so sections stack to an even pitch")
    expect(rhi[0] - rlo[0] >= 300.0, f"{rhi[0] - rlo[0]:.0f} mm clear between the rails; a boot needs 300")
    slo, shi = extent(sockets())
    expect(abs(slo[0] - rlo[0]) < 0.01 and abs(shi[0] - rhi[0]) < 0.01, "the sockets sit against the rails' inner faces")
    expect(rhi[0] - rlo[0] - 2 * SOCKET_L >= 280.0, f"{rhi[0] - rlo[0] - 2 * SOCKET_L:.0f} mm of bare rung between the sockets; a boot needs 280")
    expect(slo[2] >= lo[2] - 0.01 and shi[2] <= hi[2] + 0.01, "the sockets lie within the rails' depth")
    expect(rlo[2] >= TOE_ROOM, f"{rlo[2]:.0f} mm of toe room behind a rung; the least is {TOE_ROOM:g}")
    expect(lo[2] >= RAIL_Z - 0.01 and rlo[2] >= lo[2] and rhi[2] <= hi[2], "the rung lies within the rails' depth")
    blo, bhi = extent(bracket())
    expect(abs(blo[2]) < 0.01 and abs(bhi[2] - RAIL_Z) < 0.01, "a bracket runs from the wall to the rails' back")
    expect(bhi[1] - blo[1] < PITCH, "a bracket is shorter than a pitch")
    clo, chi = extent(cap())
    expect(abs(clo[1]) < 0.01, "a cap sits on the rail's end at Y=0")
    for name, (plo, phi) in (("bracket", (blo, bhi)), ("cap", (clo, chi))):
        expect(plo[0] >= lo[0] - 0.01 and phi[0] <= hi[0] + 0.01 and phi[2] <= hi[2] + 0.01, f"the {name} stays within the rails' width and depth")
    expect(CLIMB_LINE - out >= 250.0, f"the climber's line is {CLIMB_LINE - out:.0f} mm in front of the rails; a body needs 250")


def _review(d) -> None:
    h = DEFAULT_RUNGS * PITCH / 1000
    c = [0.0, h / 2, 0.1]
    cams = [
        {"name": "three_quarter", "pos": [1.8, h * 0.7, 2.6], "look_at": c, "fov": 45.0},
        {"name": "front", "pos": [0.0, h / 2, 4.2], "look_at": c, "fov": 35.0},
        {"name": "side", "pos": [4.0, h / 2, 0.1], "look_at": c, "fov": 35.0},
        {"name": "foot", "pos": [0.8, 0.5, 1.0], "look_at": [0.0, 0.3, 0.1], "fov": 50.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    for n in (".gdignore", "cameras.json"):
        note(review / n)


def _round(shape, role: str) -> Solid:
    return Solid(shape, role, shading="smooth", crease_deg=30.0)


def _baked(d, name: str, node: str, low: list[Solid], high: list[Solid], fillet: float = FILLET) -> dict:
    """Write one part's game GLB, bake the filleted `high` onto it and name its looks."""
    glb = d / f"{SLUG}_{name}.glb"
    rep = export_solids_glb(low, glb, node, smooth_tol_mm=ROUND_TOL_MM, smooth_ang=ROUND_ANG)
    hi, _ = bake_stage.filleted(high, fillet)
    blender_bake.bake_maps(glb, bake_stage.write_high(hi, SLUG, glb.stem), extra=BAKE_ARGS)
    blender_bake.set_looks(glb, LOOKS)
    return rep


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    checks()
    metal = "infra_metal"
    round_parts = [_round(rung(), "infra_metal_light")] + [_round(k, "control_interface") for k in sockets()]
    section = _baked(d, "section", "LadderSection", [Solid(r, metal) for r in rails(bevel=RAIL_BEVEL)] + round_parts,
                     [Solid(r, metal) for r in rails(HI_OVERRUN)] + round_parts)
    rails_only = _baked(d, "rails", "LadderRails", [Solid(r, metal) for r in rails(bevel=RAIL_BEVEL)], [Solid(r, metal) for r in rails(HI_OVERRUN)])
    brk = _baked(d, "bracket", "LadderBracket", [Solid(b, metal) for b in bracket()], [Solid(b, metal) for b in bracket()])
    capr = _baked(d, "cap", "LadderCap", [Solid(c, metal) for c in cap()], [Solid(c, metal) for c in cap()], CAP_FILLET)

    def count(rungs: int, above: int = 0) -> int:
        brackets = len({0, rungs - 1} | {i for i in range(rungs) if i % BRACKET_EVERY == 0})
        return rungs * section["triangles"] + above * rails_only["triangles"] + brackets * brk["triangles"] + 2 * capr["triangles"]

    tris = count(DEFAULT_RUNGS)
    expect(tris <= BUDGET, f"{tris} triangles at {DEFAULT_RUNGS} rungs; this ladder's budget is {BUDGET}")
    width = 2 * RAIL_X + RAIL_W
    s = Scene("Ladder", script="res://src/interact/ladder.gd")
    s.set(".", rungs=DEFAULT_RUNGS, rung_pitch_m=PITCH / 1000, first_rung_m=PITCH / 2000, climb_line_m=CLIMB_LINE / 1000,
          bracket_every=BRACKET_EVERY, body_size_m=(width / 1000, 0.0, RAIL_D / 1000), body_z_m=(RAIL_Z + RAIL_D / 2) / 1000,
          section_scene=s.ext("PackedScene", section["glb"]), rails_scene=s.ext("PackedScene", rails_only["glb"]),
          bracket_scene=s.ext("PackedScene", brk["glb"]), cap_scene=s.ext("PackedScene", capr["glb"]))
    s.node("Parts")
    s.node("Body", type_="StaticBody3D")
    s.node("Shape", parent="Body", type_="CollisionShape3D")
    s.node("Climb", script="res://src/interact/climb_transit.gd", props={"label": "ladder"})
    s.node("Grab", parent="Climb", type_="StaticBody3D", props={"collision_layer": 2, "collision_mask": 0})
    s.node("Shape", parent="Climb/Grab", type_="CollisionShape3D")
    s.write(d / f"{SLUG}.tscn")
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "Wall ladder of any height: a one-rung section (two grey-painted rails, a round bare-steel rung in orange sockets; baked wear) repeated every 0.3 m to the "
                   "instance's `rungs`, with wall brackets, rail caps and optional rails above the top landing. 0.4 m wide, "
                   "0.205 m out from the wall. Root is Ladder: it lays out the parts and sizes the collision box and the "
                   "ClimbTransit under Climb (E to climb; one climber at a time).",
        "tags": ["ladder", "rungs", "climb", "facility", "station", "sub", "shaft", "wall", "access"],
        "scene": res(d / f"{SLUG}.tscn"),
        "triangle_budget": BUDGET,
        "behaviour": {"script": "Ladder", "wiring": "none; Climb is a ClimbTransit, and a hatch's gate() may be set as Climb.gate"},
        "set_on_instance": {
            "rungs": "2 to 80; the ladder is rungs x 0.3 m tall (Ladder.rungs_for_rise(rise) for a height to climb)",
            "rails_above": "0 to 6 rail-only sections above the top landing",
            "climbable": "false for a ladder that is dressing only",
            "step_off": "where the climber steps to from the head of the climb, in the ladder's frame",
        },
        "footprint_mm": [width, DEFAULT_RUNGS * PITCH],
        "stand_out_mm": RAIL_Z + RAIL_D,
        "mount": "the wall on Z=0, the foot on Y=0, centred on X, standing out along +Z; the top landing is rungs x 0.3 m up",
        "rung_pitch_mm": PITCH,
        "first_rung_mm": PITCH / 2,
        "climb_line_mm": CLIMB_LINE,
        "keep_clear_mm": {"in_front": CLIMB_LINE + 250.0, "note": "the climber's body, from the wall, over the ladder's width"},
        "uses": USES,
        "triangles": tris,
        "triangles_per_rung": section["triangles"],
        "triangles_at": {str(n): count(n) for n in (8, 16, 32)},
    })
    return {"slug": SLUG, "triangles": tris}
