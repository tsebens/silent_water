"""tunnel_kit: the pieces a station's tunnels are built from (M32.15, #2457). A facility part (docs/asset_process.md, 10.1).

The look is the locked concept (assets/models/concepts/infrastructure/tunnel_kit/concept/, style B, Tristan
2026-12-14): brutalist poured concrete with a glass upper arch. Solid concrete lower walls to a sill, a faceted glass
arch above in steel mullions, a concrete spine along the crown with an amber neon line inside and another on top,
heavy chamfered concrete portal ribs, armoured cables in a floor trench along one side, concrete stilts where the
seabed falls away.

The sizes come from the kit (src/station_gen/tunnel_kit.gd), not the art: 2.4 m clear width to the arch's springing,
2.6 m headroom under the neon, 3.1 m over the ribs (the kit's `width_m`), and the bend pieces exactly as long as the
kit's setbacks, so the router's runs and these pieces agree. The build reads the kit's defaults and fails if they differ.

Frame of every piece (mm here, metres in the scene): floor top at Y=0, centred on X, the tunnel running along -Z (the
way a Godot node faces). The builder (src/station_gen/tunnel_builder.gd) lays them out:

- `run`: 1 m of tunnel, Z from 0 to -1; stretched along Z to a run's length and sheared in Y for its slope. Its neon is
  its own GLB under `Lamp`.
- `rib`: a concrete portal 300 deep centred on Z=0, at every joint and at most every 2 m.
- `frame`: a light steel arch inside the glass, mid-bay between two ribs.
- `bend_45`, `bend_90`: a turn to the right (+X) by 45 or 90 degrees, its vertex at the origin. The incoming leg lies
  on Z from the setback to 0, the outgoing leg leaves along the turned direction for the setback; they meet on a
  mitre with a rib on it. A left turn is the same piece, rotated to run the other way.
- `collar`: the port frame where a tunnel meets a structure: its back on Z=0 (the structure's wall), 0.6 m deep along
  -Z, with an amber outline under `Lamp`.
- `stilt`: `Column` (1 m tall, its top at Y=0; scaled in Y) and `Foot` (a pad, its top at Y=0 on the ground).
- `shaft_door`: a shaft's end wall with the tunnel's doorway, its outer face on Z=0, 0.2 m thick into -Z, from the
  slab's underside to the shaft's door height.
- `shaft_panel`: a plain wall 1 m by 1 m, 0.2 m thick (outer face on Z=0), scaled in X and Y for a shaft's sides and
  the walls above and below its doors.
- `shaft_slab`: a shaft's floor or roof, 0.4 m thick, its top at Y=0.

`tunnel_kit.tscn` is a sample laid out from these pieces, for review only. Static; no scripts.
"""
import json
import math
import re
from pathlib import Path

import build123d as bd
import numpy as np

from cadkit.solids import Solid, at, bbox_mm, box, expect, export_solids_glb
from cadkit.library import REPO, note, out_dir, res, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "tunnel_kit", "facility_parts"
USES: list[str] = []
BUDGET = 2000

# Section (mm)
CLEAR_HALF = 1200.0                  # clear width 2.4 m to the springing
SLAB = 400.0                         # floor slab under Y=0
WALL_OUT = 1400.0                    # the lower wall's outer face
SILL = 1000.0                        # top of the concrete lower wall
SILL_CHAMFER = 50.0
SPRING = 1450.0                      # the arch's springing and centre
GLASS_R, GLASS_T = 1300.0, 20.0      # the glass plane's radius and the glass's thickness
FACETS = 8                           # facets round the arch (even, so the crown is a vertex)
MULLION = (60.0, 80.0)               # a mullion's width along the glass and depth across it
SPINE_HALF = 150.0                   # the crown spines' half width
SPINE_LOW = 2620.0                   # the inside spine's underside
NEON_HALF, NEON_T = 25.0, 12.0       # a neon line's half width and how far it stands proud
TOP_SPINE_H = 125.0
RIB_IN = 1200.0                      # the ribs' inner face: the clear envelope's
RIB_OUT = 1550.0                     # the ribs' outer face: the kit's width_m / 2
RIB_DEPTH = 300.0
RIB_CHAMFER = 30.0
FRAME_T, FRAME_DEPTH = 80.0, 100.0   # the mid-bay steel arch: thickness inside the glass, depth along the run
TRENCH = (1000.0, 1150.0, 110.0)     # the cable trench on +X: inner x, outer x, depth
CABLE_R = 32.0
COLLAR_OUT, COLLAR_DEPTH = 1800.0, 600.0
OUTLINE = (1660.0, 1720.0, 15.0)     # the collar's amber outline: inner and outer radius, standing proud
STILT_W, STILT_FOOT_W, STILT_FOOT_H = 450.0, 1100.0, 300.0
SHAFT_DOOR_H = 3100.0                # a shaft's doorway wall reaches this far above its floor
SHAFT_W, SHAFT_WALL = 2 * RIB_OUT, 200.0
RUN_LEN = 1000.0
HEADROOM = 2600.0
KIT = REPO / "src" / "station_gen" / "tunnel_kit.gd"


def kit_default(name: str) -> float:
    m = re.search(rf"@export var {name}: \w+ = ([0-9.]+)", KIT.read_text())
    expect(m is not None, f"{KIT.name} declares {name}")
    return float(m.group(1))


SETBACK = {45: kit_default("bend_setback_45_m") * 1000.0, 90: kit_default("bend_setback_90_m") * 1000.0}


# ---- profiles: polygons in XY, extruded along -Z ----------------------------------------------------------------------

def arc(r: float, cy: float = SPRING, n: int = FACETS) -> list[tuple[float, float]]:
    """The arch's vertices from the +X springing over the crown to -X."""
    return [(r * math.cos(math.pi * k / n), cy + r * math.sin(math.pi * k / n)) for k in range(n + 1)]


def u_band(r_in: float, r_out: float, y0: float) -> list[tuple[float, float]]:
    """A band between two arches whose legs run straight down to y0."""
    return [(r_out, y0), *arc(r_out), (-r_out, y0), (-r_in, y0), *reversed(arc(r_in)), (r_in, y0)]


def portal(r_in: float, r_out: float) -> tuple[list, list]:
    """An outer profile (down to the slab's underside) and the clear opening inside it (up from the floor)."""
    return [(r_out, -SLAB), *arc(r_out), (-r_out, -SLAB)], [(r_in, 0.0), *arc(r_in), (-r_in, 0.0)]


def ngon(cx: float, cy: float, r: float, n: int = 8) -> list[tuple[float, float]]:
    return [(cx + r * math.cos(2 * math.pi * (k + 0.5) / n), cy + r * math.sin(2 * math.pi * (k + 0.5) / n)) for k in range(n)]


def quad(cx: float, cy: float, w: float, d: float, ang: float) -> list[tuple[float, float]]:
    """A w by d rectangle centred on (cx, cy), its w side along the direction `ang` (radians)."""
    ux, uy, vx, vy = math.cos(ang), math.sin(ang), -math.sin(ang), math.cos(ang)
    return [(cx + sx * w / 2 * ux + sy * d / 2 * vx, cy + sx * w / 2 * uy + sy * d / 2 * vy)
            for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]


def face(pts, holes=()) -> bd.Face:
    outer = bd.Wire.make_polygon([bd.Vector(x, y, 0) for x, y in pts], close=True)
    inner = [bd.Wire.make_polygon([bd.Vector(x, y, 0) for x, y in h], close=True) for h in holes]
    return bd.Face(outer, inner)


def extrude(f: bd.Face, z0: float, z1: float) -> bd.Part:
    """A face swept from Z=z0 to Z=z1 (z1 < z0)."""
    return at(bd.extrude(f, amount=z0 - z1, dir=(0, 0, -1)), z=z0)


def run_profile() -> dict[str, list[bd.Face]]:
    """The run's cross-section by role; the `neon` role is the lamp GLB's."""
    tx0, tx1, td = TRENCH
    shell = [(-WALL_OUT, -SLAB), (WALL_OUT, -SLAB), (WALL_OUT, SILL), (CLEAR_HALF + SILL_CHAMFER, SILL),
             (CLEAR_HALF, SILL - SILL_CHAMFER), (CLEAR_HALF, 0.0), (tx1, 0.0), (tx1, -td), (tx0, -td), (tx0, 0.0),
             (-CLEAR_HALF, 0.0), (-CLEAR_HALF, SILL - SILL_CHAMFER), (-CLEAR_HALF - SILL_CHAMFER, SILL),
             (-WALL_OUT, SILL)]
    gi, go = GLASS_R - GLASS_T / 2, GLASS_R + GLASS_T / 2
    glass = u_band(gi, go, SILL)
    mullions = [quad(x, y, MULLION[1], MULLION[0], math.atan2(y - SPRING, x)) for x, y in arc(GLASS_R)]
    for sx in (1, -1):               # the sill rail under the glass
        mullions.append(quad(sx * GLASS_R, SILL + MULLION[0] / 2, MULLION[1], MULLION[0], 0.0))
    crown_in = SPRING + gi
    spine = [(-SPINE_HALF, SPINE_LOW), (SPINE_HALF, SPINE_LOW), (SPINE_HALF, crown_in - 30.0), (0.0, crown_in + 5.0),
             (-SPINE_HALF, crown_in - 30.0)]
    top = SPRING + go - 35.0
    top_spine = [(-SPINE_HALF, top), (SPINE_HALF, top), (SPINE_HALF, top + TOP_SPINE_H), (-SPINE_HALF, top + TOP_SPINE_H)]
    neon_in = [(-NEON_HALF, SPINE_LOW - NEON_T), (NEON_HALF, SPINE_LOW - NEON_T), (NEON_HALF, SPINE_LOW + 1.0),
               (-NEON_HALF, SPINE_LOW + 1.0)]
    ty = top + TOP_SPINE_H
    neon_top = [(-NEON_HALF, ty - 1.0), (NEON_HALF, ty - 1.0), (NEON_HALF, ty + NEON_T), (-NEON_HALF, ty + NEON_T)]
    cables = [ngon(tx0 + 2 * CABLE_R * (k + 0.5) + 5.0 * k, -td + CABLE_R, CABLE_R) for k in range(2)]
    return {
        "concrete": [face(shell), face(spine), face(top_spine)],
        "glass": [face(glass)],
        "infra_metal": [face(m) for m in mullions],
        "pipe_metal": [face(c) for c in cables],
        "neon": [face(neon_in), face(neon_top)],
    }


def run_solids(z0: float, z1: float) -> tuple[list[Solid], list[Solid]]:
    body, lamp = [], []
    for role, faces in run_profile().items():
        part = None
        for f in faces:
            p = extrude(f, z0, z1)
            part = p if part is None else part.fuse(p)
        if role == "neon":
            lamp.append(Solid(part, "infra_lamp_amber"))
        else:
            body.append(Solid(part, role))
    return body, lamp


def rib_part() -> bd.Part:
    outer, opening = portal(RIB_IN, RIB_OUT)
    p = extrude(face(outer, [opening]), RIB_DEPTH / 2, -RIB_DEPTH / 2)
    return bd.chamfer(p.edges().filter_by(bd.Axis.Z, reverse=True), RIB_CHAMFER)


def frame_part() -> bd.Part:
    r_out = GLASS_R - GLASS_T / 2 - 2.0
    band = u_band(r_out - FRAME_T, r_out, SILL)
    return extrude(face(band), FRAME_DEPTH / 2, -FRAME_DEPTH / 2)


# ---- bends ------------------------------------------------------------------------------------------------------------

def _half_space(nx: float, nz: float, offset: float = 0.0) -> bd.Part:
    """Everything on the side that (nx, 0, nz) points to of the vertical plane `offset` mm along it from the origin."""
    big = 40000.0
    b = bd.Box(big, big, big, align=(bd.Align.MIN, bd.Align.CENTER, bd.Align.CENTER))
    return at(at(b, x=offset), ry=math.degrees(math.atan2(-nz, nx)))


def bend_solids(deg: int) -> tuple[list[Solid], list[Solid], dict]:
    """A right turn by `deg`: the incoming leg on Z from the setback to 0, the outgoing leg turned toward +X."""
    s = SETBACK[deg]
    th = math.radians(deg)
    ua = (0.0, 1.0)                                  # (x, z): leg A, away from the vertex
    ub = (math.sin(th), -math.cos(th))               # leg B, away from the vertex
    nl = math.hypot(ua[0] - ub[0], ua[1] - ub[1])
    n = ((ua[0] - ub[0]) / nl, (ua[1] - ub[1]) / nl)  # unit normal of the mitre, toward leg A
    drop_a = _half_space(-n[0], -n[1])              # leg A keeps the side n points to, leg B the other
    drop_b = _half_space(*n)
    spare = RIB_OUT + 500.0                          # the legs are swept past the vertex, then cut on the mitre
    body_a, lamp_a = run_solids(s, -spare)
    rot_b = 180.0 - deg                              # leg A turned onto leg B's line
    pieces: dict[str, list] = {}
    for solids, kind in ((body_a, "body"), (lamp_a, "lamp")):
        for sol in solids:
            a = sol.shape.cut(drop_a)
            b = at(sol.shape, ry=rot_b).cut(drop_b)
            pieces.setdefault(kind, []).append(Solid(a.fuse(b), sol.role))
    # The mitre's rib: half on each leg, each half swept along its own leg so its opening follows that leg's walls.
    outer, opening = portal(RIB_IN, RIB_OUT)
    rib_long = extrude(face(outer, [opening]), s + spare, -spare)
    half = RIB_DEPTH / 2
    rib_a = rib_long.cut(drop_a).cut(_half_space(n[0], n[1], half))
    rib_b = at(rib_long, ry=rot_b).cut(drop_b).cut(_half_space(-n[0], -n[1], half))
    rib = rib_a.fuse(rib_b)
    body = pieces["body"]
    concrete = next(sol for sol in body if sol.role == "concrete")
    body[body.index(concrete)] = Solid(concrete.shape.fuse(rib), "concrete")
    info = {"setback_mm": s, "out_dir": ub}
    return body, pieces["lamp"], info


# ---- collar, stilt, shaft ---------------------------------------------------------------------------------------------

def collar_solids() -> tuple[list[Solid], list[Solid]]:
    outer, opening = portal(RIB_IN, COLLAR_OUT)
    p = extrude(face(outer, [opening]), 0.0, -COLLAR_DEPTH)
    p = bd.chamfer(p.edges().filter_by(bd.Axis.Z, reverse=True).group_by(bd.Axis.Z)[0], RIB_CHAMFER * 2)
    r0, r1, proud = OUTLINE
    outline = extrude(face(u_band(r0, r1, 0.0)), -COLLAR_DEPTH + 1.0, -COLLAR_DEPTH - proud)
    return [Solid(p, "concrete")], [Solid(outline, "infra_lamp_amber")]


def stilt_solids() -> tuple[list[Solid], list[Solid]]:
    col = at(box(STILT_W, RUN_LEN, STILT_W, chamfer_mm=0.0, base_z=False), y=-RUN_LEN / 2)
    col = bd.chamfer(col.edges().filter_by(bd.Axis.Y), 40.0)
    foot = at(box(STILT_FOOT_W, STILT_FOOT_H, STILT_FOOT_W, chamfer_mm=40.0, base_z=False), y=-STILT_FOOT_H / 2 + 150.0)
    return [Solid(col, "concrete")], [Solid(foot, "concrete_dark")]


def shaft_door_solids() -> list[Solid]:
    _, opening = portal(RIB_IN, RIB_OUT)
    outer = [(SHAFT_W / 2, -SLAB), (SHAFT_W / 2, SHAFT_DOOR_H), (-SHAFT_W / 2, SHAFT_DOOR_H), (-SHAFT_W / 2, -SLAB)]
    p = extrude(face(outer, [opening]), 0.0, -SHAFT_WALL)
    return [Solid(p, "concrete")]


def shaft_panel_solids() -> list[Solid]:
    return [Solid(at(box(1000.0, 1000.0, SHAFT_WALL, base_z=False), y=500.0, z=-SHAFT_WALL / 2), "concrete")]


def shaft_slab_solids() -> list[Solid]:
    length = kit_default("shaft_length_m") * 1000.0
    return [Solid(at(box(SHAFT_W, SLAB, length, chamfer_mm=20.0, base_z=False), y=-SLAB / 2), "concrete")]


# ---- checks -----------------------------------------------------------------------------------------------------------

def _lo_hi(solids: list[Solid]):
    lo = [min(bbox_mm(s.shape)[0][i] for s in solids) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in solids) for i in range(3)]
    return lo, hi


def _probe(shape, x: float, y: float, z: float) -> bool:
    """True when the shape is solid at the point."""
    return shape.is_inside(bd.Vector(x, y, z))


def check_clear(name: str, solids: list[Solid], zs: list[float]) -> None:
    """Nothing inside the clear envelope: 2.4 m wide to the springing, the rib's arch above it, 2.6 m at the centre."""
    pts = []
    for z in zs:
        for y in (10.0, 500.0, 1000.0, 1440.0):
            pts += [(x, y, z) for x in (-CLEAR_HALF + 5.0, 0.0, CLEAR_HALF - 5.0)]
        for k in range(1, FACETS):
            a = math.pi * k / FACETS
            r = (RIB_IN - 5.0) * math.cos(math.pi / (2 * FACETS))    # inside the facets' chords
            pts.append((r * math.cos(a), min(SPRING + r * math.sin(a), HEADROOM - 5.0), z))
        pts.append((0.0, HEADROOM - 5.0, z))
    for s in solids:
        for x, y, z in pts:
            expect(not _probe(s.shape, x, y, z), f"{name}: {s.role} intrudes on the clear envelope at "
                                                  f"({x:.0f}, {y:.0f}, {z:.0f}) mm")


def checks_run(body: list[Solid], lamp: list[Solid]) -> None:
    lo, hi = _lo_hi(body + lamp)
    expect(abs(hi[2]) < 0.01 and abs(lo[2] + RUN_LEN) < 0.01, f"run: 1 m along -Z from Z=0; got Z {lo[2]}..{hi[2]}")
    expect(abs(lo[0] + hi[0]) < 0.01, "run: centred on X")
    expect(hi[0] <= RIB_OUT, f"run: within the ribs' width; half width {hi[0]:.0f} mm")
    expect(abs(lo[1] + SLAB) < 0.01, f"run: the slab's underside {SLAB:g} mm under the floor; got {lo[1]}")
    check_clear("run", body + lamp, [-500.0])
    floor = next(s for s in body if s.role == "concrete").shape
    expect(_probe(floor, 0.0, -10.0, -500.0) and not _probe(floor, 0.0, 10.0, -500.0), "run: floor top at Y=0")


def checks_rib(rib: bd.Part) -> None:
    lo, hi = bbox_mm(rib)
    expect(abs(hi[0] - RIB_OUT) < 0.01 and abs(lo[0] + RIB_OUT) < 0.01,
           f"rib: outer width {2 * RIB_OUT:g} mm, the kit's width_m; got X {lo[0]}..{hi[0]}")
    expect(abs(hi[2] - RIB_DEPTH / 2) < 0.01, "rib: centred on Z=0")
    check_clear("rib", [Solid(rib, "concrete")], [0.0])


def checks_bend(deg: int, body: list[Solid], lamp: list[Solid], info: dict) -> None:
    s = info["setback_mm"]
    # The mitre's rib reaches past the leg at the outer corner, into the joint's own rib; the glass shows the leg.
    lo, hi = _lo_hi([sol for sol in body if sol.role == "glass"] + lamp)
    expect(abs(hi[2] - s) < 0.5, f"bend_{deg}: incoming leg from Z={s:g} (the kit's setback); got {hi[2]:.1f}")
    ox, oz = info["out_dir"]
    reach = max(v.X * ox + v.Z * oz for sol in body + lamp if sol.role != "concrete" for v in sol.shape.vertices())
    expect(abs(reach - s) < 0.5, f"bend_{deg}: outgoing leg ends {s:g} mm from the vertex along its line; got {reach:.1f}")
    inner = WALL_OUT * math.tan(math.radians(deg) / 2)
    expect(inner <= s, f"bend_{deg}: the setback ({s:g} mm) leaves the inner wall a length ({inner:.0f} mm needed)")
    check_clear(f"bend_{deg}", body + lamp, [s - 50.0])


def _review(d: Path) -> None:
    sea = {"light": "sea", "reach": 60.0}
    cams = [
        {"name": "outside", "pos": [9.0, 4.5, 6.0], "look_at": [0.0, 0.5, -5.0], "fov": 50.0, **sea},
        {"name": "outside_bend", "pos": [-6.0, 6.0, -16.0], "look_at": [1.0, 0.5, -10.0], "fov": 55.0, **sea},
        {"name": "inside", "pos": [0.0, 1.6, -1.2], "look_at": [0.0, 1.5, -9.0], "fov": 70.0, **sea},
        {"name": "inside_white", "pos": [0.0, 1.6, -1.2], "look_at": [0.0, 1.5, -9.0], "fov": 70.0},
        {"name": "collar", "pos": [-4.5, 2.6, -4.0], "look_at": [0.0, 1.4, -0.6], "fov": 50.0, **sea},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    for n in (".gdignore", "cameras.json"):
        note(review / n)


# ---- scenes -----------------------------------------------------------------------------------------------------------

def _scene(d: Path, name: str, root: str, body: list[Solid], lamp: list[Solid] | None = None,
           names: tuple[str, str] = ("Body", "Lamp")) -> int:
    rb = export_solids_glb(body, d / f"{SLUG}_{name}.glb", root + names[0])
    tris = rb["triangles"]
    s = Scene(root, script=None)
    s.node(names[0], instance=rb["glb"])
    if lamp:
        rl = export_solids_glb(lamp, d / f"{SLUG}_{name}_{names[1].lower()}.glb", root + names[1])
        tris += rl["triangles"]
        s.node(names[1], instance=rl["glb"])
    s.write(d / f"{SLUG}_{name}.tscn")
    expect(tris < BUDGET, f"{name}: {tris} triangles; the budget is under {BUDGET}")
    return tris


def _xf(x: float = 0.0, y: float = 0.0, z: float = 0.0, ry: float = 0.0, sx: float = 1.0, sy: float = 1.0,
        sz: float = 1.0, shear_y: float = 0.0) -> Xform:
    """A placement in metres: rotate about Y by ry degrees, scale, and shear Y by Z (rise per metre along -Z)."""
    c, s = math.cos(math.radians(ry)), math.sin(math.radians(ry))
    rot = [[c, 0.0, s], [0.0, 1.0, 0.0], [-s, 0.0, c]]
    shear = np.array([[1.0, 0.0, 0.0], [0.0, 1.0, -shear_y], [0.0, 0.0, 1.0]])
    basis = np.array(rot) @ shear @ np.diag([sx, sy, sz])
    return Xform(basis, (x, y, z))


def sample(d: Path, scenes: dict[str, str]) -> None:
    """A short route for review: a collar, a straight run on stilts, a right bend, a rising run and a shaft."""
    s = Scene("TunnelKitSample", script=None)
    k = [0]

    def put(piece: str, xf: Xform) -> None:
        k[0] += 1
        s.node(f"{piece.title().replace('_', '')}{k[0]}", instance=scenes[piece], props={"transform": xf})

    put("collar", _xf())
    put("run", _xf(sz=8.5))
    for z in (0.0, -2.0, -4.0, -6.0):
        put("rib", _xf(z=z - 0.6 if z == 0.0 else z))
    for z in (-1.0, -3.0, -5.0, -7.0):
        put("frame", _xf(z=z))
    for z in (-4.0, -6.0):
        put("stilt", _xf(z=z, y=-SLAB / 1000.0))
    put("bend_90", _xf(z=-10.0))                      # vertex at (0, -10); out along +X
    put("run", _xf(x=1.5, z=-10.0, ry=-90.0, sz=4.0, shear_y=0.15))
    for x in (1.5, 3.5, 5.5):
        put("rib", _xf(x=x, y=(x - 1.5) * 0.15, z=-10.0, ry=-90.0))
    s.write(d / f"{SLUG}.tscn")


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    tris: dict[str, int] = {}
    body, lamp = run_solids(0.0, -RUN_LEN)
    checks_run(body, lamp)
    tris["run"] = _scene(d, "run", "TunnelRun", body, lamp)
    rib = rib_part()
    checks_rib(rib)
    tris["rib"] = _scene(d, "rib", "TunnelRib", [Solid(rib, "concrete")])
    fr = frame_part()
    check_clear("frame", [Solid(fr, "infra_metal")], [0.0])
    tris["frame"] = _scene(d, "frame", "TunnelFrame", [Solid(fr, "infra_metal")])
    bends = {}
    for deg in (45, 90):
        b_body, b_lamp, info = bend_solids(deg)
        checks_bend(deg, b_body, b_lamp, info)
        tris[f"bend_{deg}"] = _scene(d, f"bend_{deg}", f"TunnelBend{deg}", b_body, b_lamp)
        bends[deg] = info
    c_body, c_lamp = collar_solids()
    check_clear("collar", c_body, [-COLLAR_DEPTH / 2])
    tris["collar"] = _scene(d, "collar", "TunnelCollar", c_body, c_lamp)
    col, foot = stilt_solids()
    tris["stilt"] = _scene(d, "stilt", "TunnelStilt", col, foot, names=("Column", "Foot"))
    door = shaft_door_solids()
    check_clear("shaft_door", door, [-SHAFT_WALL / 2])
    tris["shaft_door"] = _scene(d, "shaft_door", "TunnelShaftDoor", door)
    tris["shaft_panel"] = _scene(d, "shaft_panel", "TunnelShaftPanel", shaft_panel_solids())
    tris["shaft_slab"] = _scene(d, "shaft_slab", "TunnelShaftSlab", shaft_slab_solids())
    scenes = {n: res(d / f"{SLUG}_{n}.tscn") for n in tris}
    sample(d, scenes)
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "Tunnel kit: the pieces a station's tunnels are built from (style B: brutalist concrete with a glass "
                   "upper arch). Runs (1 m, stretched along -Z and sheared for slope; neon under `Lamp`), portal ribs, "
                   "mid-bay steel frames, 45 and 90 degree right bends (vertex at the origin, legs as long as the "
                   "kit's setbacks), the port collar (back on Z=0, amber outline under `Lamp`), stilts (`Column` "
                   "scaled in Y, `Foot`) and shaft pieces (door wall, panel, slab). Laid out by "
                   "src/station_gen/tunnel_builder.gd; tunnel_kit.tscn is a review sample.",
        "tags": ["tunnel", "facility", "station", "kit", "concrete", "glass", "neon", "amber", "static"],
        "scene": res(d / f"{SLUG}.tscn"),
        "variants": scenes,
        "footprint_mm": [2 * RIB_OUT, RUN_LEN],
        "stand_out_mm": 0.0,
        "mount": "floor top at Y=0, centred on X, the tunnel along -Z",
        "anchor": "Lamp (node) on run, bends and collar",
        "sizes_mm": {"clear_width": 2 * CLEAR_HALF, "headroom": HEADROOM, "width": 2 * RIB_OUT, "slab": SLAB,
                     "rib_depth": RIB_DEPTH, "collar_depth": COLLAR_DEPTH, "shaft_door_height": SHAFT_DOOR_H,
                     "shaft_wall": SHAFT_WALL, "spring": SPRING},
        "setbacks_mm": {str(k): v for k, v in SETBACK.items()},
        "uses": USES,
        "triangles": max(tris.values()),
    })
    return {"slug": SLUG, "triangles": max(tris.values())}
