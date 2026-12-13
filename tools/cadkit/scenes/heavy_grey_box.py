"""heavy_grey_box: the heavy sub's interior shell, a grey box built from `assets/models/vehicles/heavy/program.yaml` (M30.2, #2177;
concept #2166, program #2176).

The hull envelope with its wall, the two decks, the bulkheads, an opening at every boundary of the program's door graph
(a watertight door through a wall, a deck hatch through a slab), and the two round exterior hatches. No fittings: stations,
seats, doors and ladders are placed on this shell by later arcs. One mass of one palette role, so the layout reads as
separate rooms when walked.

How it is made: every compartment's interior box is grown by the hull wall (0.2 m) and the boxes are joined with the
main body's fill, clipped to the envelope box; the interiors are then cut out, and the openings. Where the program leaves
less than the wall between two rooms or to the roof or keel, the program's own gap is the wall (the cockpit door's wall is
0.1 m, the roof and keel are 0.1 m). The profile's taper and the wings' shape are the look arcs' work: this is a rectilinear shell whose rooms and
openings are the program's.

Fittings (M30.3, #2178), in the same scene: a `capsule_wall_hatch` in every door opening and a `pressure_hatch` in every deck
hatch and in the top and bottom exterior hatches; the `ladder` part at each ladder connection (#2432); the glass chin bubble over the
cockpit (the shell is cut away in the bubble's volume and the glass fills it, full height, so the pilots see forward and down);
and a placeholder block at every station, seat and fixture. Hatches and blocks stay out of the shell mesh (`Shell`), so the
openings in it stay open; the blocks and glass are one second mesh (`Fittings`). Each hatch is scaled to its opening:
the capsule hatch's clear 0.6 x 1.2 m by (door width / 0.6, door height / 1.2) so it fills the program's 0.78 x 1.95 door, and the
pressure hatch's clear 0.70 m by (opening diameter / 0.70). The operator side of a door is room `a`.

Frame (the program's, `vehicles` group): sub-local, bow toward -Z, +X starboard, Y up, origin at the hull's centre. Built in
millimetres; the scene is in metres. Anchors (Marker3D): one per compartment at its floor centre (`room_<id>`), one per
connection (`door_...`, `deck_hatch_...`, `ladder_...`) and the exterior hatches, all taken from the program.
"""
import json
import math
from pathlib import Path

import build123d as bd
import yaml

from cadkit.library import note, out_dir, res, scene_module, scene_path, write_entry, REPO
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "heavy_grey_box", "vehicles"
USES: list[str] = ["capsule_wall_hatch", "pressure_hatch", "ladder"]

PROGRAM = REPO / "assets" / "models" / "vehicles" / "heavy" / "program.yaml"
PLAYER_RADIUS_MM, PLAYER_HEIGHT_MM = 300.0, 1750.0      # src/player/player.tscn: the capsule
EPS = 2.0                                               # probe margin, mm
HATCH_SIDES = 16                                        # round openings are prisms
CAPSULE_CLEAR = (0.6, 1.2)                              # capsule_wall_hatch's clear opening (m), see its catalogue entry
PRESSURE_CLEAR = 0.70                                   # pressure_hatch's clear opening (m)
CHIN_CENTRE = (0.0, 1.3, -4.6)                          # the chin bubble's ellipsoid: centred on the cockpit's rear glass line
CHIN_SEMI = (1.7, 1.7, 1.9)                             # reaches the bow (z -6.5) and a wall's width past the sides; clipped to the cockpit's floor line and the roof
LADDER_Z_OFF = 0.3                                      # the ladder's rails stand inside the deck hatch's round, this far toward +Z
LADDER_RAILS_ABOVE = 3                                  # rail-only sections above the top landing: handholds past the upper floor
LADDER_STEP_OFF_M = 0.65                                # from the head of the climb onto the upper floor, clear of the hatch's round
STATION_HEIGHT = {"seat": 0.9, "table": 0.9, "desk": 1.0, "panel": 1.8, "storage": 1.0, "machine": 1.4}


def mm(v: float) -> float:
    return v * 1000.0


def load() -> dict:
    return yaml.safe_load(PROGRAM.read_text())


def bx(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float) -> bd.Shape:
    """A box from metre bounds (program units), as a solid in mm."""
    b = bd.Box(mm(x1 - x0), mm(y1 - y0), mm(z1 - z0), align=(bd.Align.MIN,) * 3)
    return b.moved(bd.Location((mm(x0), mm(y0), mm(z0))))


def column(x: float, z: float, y0: float, y1: float, flat_to_flat_m: float) -> bd.Shape:
    """A vertical prism of HATCH_SIDES sides whose flat-to-flat width is `flat_to_flat_m`, from y0 to y1 (metres)."""
    r = mm(flat_to_flat_m) / 2 / math.cos(math.pi / HATCH_SIDES)
    pts = [(x * 1000 + r * math.cos(2 * math.pi * k / HATCH_SIDES), z * 1000 + r * math.sin(2 * math.pi * k / HATCH_SIDES)) for k in range(HATCH_SIDES)]
    with bd.BuildPart() as p:
        with bd.BuildSketch(bd.Plane.XZ.offset(-mm(y0))):          # XZ plane faces -Y; offset is along its normal
            with bd.BuildLine():
                bd.Polyline(*[(px, pz) for px, pz in pts], close=True)
            bd.make_face()
        bd.extrude(amount=-mm(y1 - y0))
    return p.part


def vol(a: bd.Shape, b: bd.Shape) -> float:
    try:
        return float((a & b).volume)
    except Exception:
        return 0.0


def opening_cut(c: dict, o: dict, slab: float) -> tuple[bd.Shape, bd.Shape]:
    """(the cut, the probe) of a connection. A door is a rectangle through a wall whose normal is its axis (the program places
    it on the wall plane); a deck hatch is a round column through the slab. The probe is the clear opening shrunk by EPS."""
    x, y, z = c["at"]
    if c["kind"] == "door":
        w, h = o["door_width_m"] * o["door_scale"], o["door_height_m"] * o["door_scale"]
        if c["axis"] == "x":
            return bx(x - 0.5, x + 0.5, y, y + h, z - w / 2, z + w / 2), bx(x - 0.3, x + 0.3, y + EPS / 1000, y + h - EPS / 1000, z - w / 2 + EPS / 1000, z + w / 2 - EPS / 1000)
        return bx(x - w / 2, x + w / 2, y, y + h, z - 0.5, z + 0.5), bx(x - w / 2 + EPS / 1000, x + w / 2 - EPS / 1000, y + EPS / 1000, y + h - EPS / 1000, z - 0.3, z + 0.3)
    d = o["hatch_diameter_m"] * o["deck_hatch_scale"]
    return column(x, z, y - 0.5, y + 0.5, d), column(x, z, y - 0.3, y + 0.3, d - 2 * EPS / 1000)


def door_axis(c: dict, rooms: dict) -> str:
    """The wall normal of a door: the axis along which its two rooms are separated."""
    a, b = rooms[c["a"]], rooms[c["b"]]
    gx = max(a[0], b[0]) - min(a[1], b[1])
    gz = max(a[4], b[4]) - min(a[5], b[5])
    return "x" if gx > gz else "z"


def ellipsoid(centre: tuple[float, float, float], semi: tuple[float, float, float]) -> bd.Shape:
    """An ellipsoid in mm, from metre centre and semi-axes."""
    e = bd.scale(bd.Sphere(1000.0), by=tuple(mm(a) / 1000.0 for a in semi))
    return e.moved(bd.Location(tuple(mm(c) for c in centre)))


def chin_volume(p: dict) -> bd.Shape:
    """The bubble's outer volume: the ellipsoid, the half in front of the cockpit's rear line."""
    r = p["compartments"]["cockpit"]
    env = p["envelope"]
    half = bx(-10, 10, r[2] - env["wall_m"], env["top_y_m"], -10, r[5])        # the floor's wall below, the roof above
    return ellipsoid(CHIN_CENTRE, CHIN_SEMI) & half


def shell(p: dict) -> tuple[bd.Shape, dict[str, bd.Shape], list[tuple[str, dict, bd.Shape]], bd.Shape]:
    """(the shell solid, the cavity of each room, [(connection id, connection, its probe)], the chin glass)."""
    env, rooms = p["envelope"], p["compartments"]
    wall = env["wall_m"]
    half_span = env["wingspan_m"] / 2
    clip = bx(-half_span, half_span, env["bottom_y_m"], env["top_y_m"], -env["length_m"] / 2, env["length_m"] / 2)
    mass = None
    for r in rooms.values():
        g = bx(r[0] - wall, r[1] + wall, r[2] - wall, r[3] + wall, r[4] - wall, r[5] + wall)
        mass = g if mass is None else mass + g
    body = [rooms[k] for k in ("upper_deck", "lower_deck", "engineering")]       # the main body is one solid mass between its rooms
    bz0, bz1 = min(r[4] for r in body) - wall, max(r[5] for r in body) + wall
    mass = mass + bx(-1.6 - wall, 1.6 + wall, env["bottom_y_m"], env["top_y_m"], bz0, bz1)
    mass = mass & clip
    chin = chin_volume(p)
    mass = mass - chin
    cavities = {k: bx(*r) for k, r in rooms.items()}
    glass = chin - cavities["cockpit"]
    for cav in cavities.values():
        mass = mass - cav
    probes = []
    for cid, c in p["connections"].items():
        if c["kind"] == "ladder":
            continue
        c = dict(c)
        if c["kind"] == "door":
            c["axis"] = door_axis(c, {k: v for k, v in rooms.items()})
        cut, probe = opening_cut(c, p["openings"], env["deck_slab_m"])
        mass = mass - cut
        probes.append((cid, c, probe))
    hatch_d = p["openings"]["hatch_diameter_m"] * p["openings"]["wall_hatch_scale"]
    for hid, h in p["exterior_hatches"].items():
        x, y, z = h["at"]
        up = h["axis"][1] > 0
        mass = mass - column(x, z, y - 0.3 if up else y - 0.05, y + 0.05 if up else y + 0.3, hatch_d)
        # the cut runs from the room's ceiling or floor through the wall
        mass = mass - (column(x, z, y - 0.4, y + 0.05, hatch_d) if up else column(x, z, y - 0.05, y + 0.4, hatch_d))
    return mass, cavities, probes, glass


def check(p: dict, mass: bd.Shape, cavities: dict, probes: list) -> None:
    env, clr, o = p["envelope"], p["clearances"], p["openings"]
    rooms = p["compartments"]
    # envelope: the program's length and wingspan, within the program's height
    lo, hi = bbox_mm(mass)
    expect(abs((hi[0] - lo[0]) - mm(env["wingspan_m"])) <= 50, f"wingspan {hi[0]-lo[0]:.0f} mm; the program's is {mm(env['wingspan_m']):.0f}")
    expect(abs(lo[2] + mm(env["length_m"]) / 2) <= 250 and hi[2] <= mm(env["length_m"]) / 2 + 1, f"hull runs z {lo[2]:.0f} to {hi[2]:.0f} mm; the program's body is {mm(env['length_m']):.0f} long")
    expect(lo[1] >= mm(env["bottom_y_m"]) - 1 and hi[1] <= mm(env["top_y_m"]) + 1, "hull stays inside the program's keel and top")
    # wall: 0.2 m at the bow, the flanks and the stern (the roof and keel are the program's gap, see the module note)
    for room, side, edge in (("wing_port", "port tip", (-1, 0)), ("wing_starboard", "starboard tip", (1, 1)),
                             ("engineering", "port flank", (-1, 0)), ("engineering", "starboard flank", (1, 1)), ("engineering", "stern", (1, 5))):
        r = rooms[room]
        sign, i = edge
        # a probe cube that spans the wall's thickness, in the room's mid height and length
        mid_y, mid_z, mid_x = (r[2] + r[3]) / 2, (r[4] + r[5]) / 2, (r[0] + r[1]) / 2
        if i in (0, 1):
            a, b = sorted((r[i] + 0.001 * sign, r[i] + sign * (env["wall_m"] - 0.001)))
            solid = bx(a, b, mid_y - 0.1, mid_y + 0.1, mid_z - 0.1, mid_z + 0.1)
        else:
            a, b = sorted((r[i] + 0.001 * sign, r[i] + sign * (env["wall_m"] - 0.001)))
            solid = bx(mid_x - 0.1, mid_x + 0.1, mid_y - 0.1, mid_y + 0.1, a, b)
        v, full = vol(solid, mass), float(solid.volume)
        expect(v >= full - 1.0, f"the {side} wall is thinner than {env['wall_m']} m at {room}")
    # deck head clearance: a column of the head clearance stands in every walked room
    head = mm(clr["head_clear_m"])
    for room in ("cockpit", "upper_deck", "lower_deck", "wing_port", "wing_starboard", "engineering"):
        r = rooms[room]
        cx, cz = mm((r[0] + r[1]) / 2), mm((r[4] + r[5]) / 2)
        floor = mm(r[2])
        col = bd.Box(100, head, 100, align=(bd.Align.CENTER, bd.Align.MIN, bd.Align.CENTER)).moved(bd.Location((cx, floor, cz)))
        expect(vol(col, mass) < 1.0, f"{room}: a {head:.0f} mm column does not fit under its ceiling (the deck head clearance)")
        expect(r[3] - r[2] >= clr["head_clear_m"] - 1e-6, f"{room} is lower than the program's head clearance")
    # openings: size, and nothing in the way
    w, h = o["door_width_m"] * o["door_scale"], o["door_height_m"] * o["door_scale"]
    expect(mm(w) >= mm(clr["hatch_width_m"]), f"door opening width {mm(w):.0f} mm is under the program's {mm(clr['hatch_width_m']):.0f}")
    expect(mm(h) >= mm(clr["hatch_height_m"]), f"door opening height {mm(h):.0f} mm is under the program's {mm(clr['hatch_height_m']):.0f}")
    expect(mm(w) >= 2 * PLAYER_RADIUS_MM and mm(h) >= PLAYER_HEIGHT_MM, "the player capsule does not fit a door opening")
    expect(mm(o["hatch_diameter_m"] * o["deck_hatch_scale"]) >= 2 * PLAYER_RADIUS_MM, "the player capsule does not fit a deck hatch")
    expect(mm(clr["aisle_min_m"]) >= 2 * PLAYER_RADIUS_MM, "the aisle is narrower than the capsule")
    for cid, c, probe in probes:
        expect(vol(probe, mass) < 1.0, f"opening {cid} is blocked in the built shell")
    # the opening graph: the rooms each opening's probe touches, from the geometry, are the program's pairs
    found = set()
    for cid, c, probe in probes:
        box = probe.bounding_box()
        reach = bd.Box(box.size.X + 400 if c["kind"] == "door" and c["axis"] == "x" else box.size.X,
                       box.size.Y + (400 if c["kind"] == "deck_hatch" else 0), box.size.Z + 400 if c["kind"] == "door" and c["axis"] == "z" else box.size.Z,
                       align=(bd.Align.CENTER,) * 3).moved(bd.Location((box.center().X, box.center().Y, box.center().Z)))
        touched = frozenset(k for k, cav in cavities.items() if vol(reach, cav) > 1.0)
        expect(len(touched) == 2, f"opening {cid} joins {sorted(touched)}; an opening joins exactly two rooms")
        found.add(touched)
    want = {frozenset((c["a"], c["b"])) for c in p["connections"].values() if c["kind"] in ("door", "deck_hatch")}
    expect(found == want, f"the shell's openings join {sorted(map(sorted, found))}; the program's graph is {sorted(map(sorted, want))}")
    ladders = [(c["a"], c["b"]) for c in p["connections"].values() if c["kind"] == "ladder"]
    expect(all(frozenset(l) in found for l in ladders), "a ladder has no deck hatch to pass through")
    # aisles: in every room with two or more ways in, the empty shell is at least aisle_min wide
    ways: dict[str, int] = {}
    for c in p["connections"].values():
        if c["kind"] != "ladder":
            ways[c["a"]] = ways.get(c["a"], 0) + 1
            ways[c["b"]] = ways.get(c["b"], 0) + 1
    for room, n in ways.items():
        if n >= 2:
            r = rooms[room]
            expect(min(r[1] - r[0], r[5] - r[4]) >= clr["aisle_min_m"], f"{room} is narrower than the aisle minimum")


def door_frame(p: dict, c: dict) -> dict:
    """Where a door's capsule hatch stands: the opening's centre on the face of room `a` (the operator's side), the hatch's +Z
    toward the operator, X right as the operator faces the wall. Metres."""
    rooms, o = p["compartments"], p["openings"]
    ra, rb = rooms[c["a"]], rooms[c["b"]]
    x, y, z = c["at"]
    w, h = o["door_width_m"] * o["door_scale"], o["door_height_m"] * o["door_scale"]
    if door_axis(c, rooms) == "x":
        toward_b = rb[0] >= ra[1] - 1e-6
        face = ra[1] if toward_b else ra[0]
        d = (-1.0, 0.0, 0.0) if toward_b else (1.0, 0.0, 0.0)
        centre = (face, y + h / 2, z)
    else:
        toward_b = rb[4] >= ra[5] - 1e-6
        face = ra[5] if toward_b else ra[4]
        d = (0.0, 0.0, -1.0) if toward_b else (0.0, 0.0, 1.0)
        centre = (x, y + h / 2, face)
    right = (d[2], 0.0, -d[0])                      # up x d
    return {"centre": centre, "z": d, "x": right, "scale": (w / CAPSULE_CLEAR[0], h / CAPSULE_CLEAR[1], w / CAPSULE_CLEAR[0]),
            "clear": (w, h), "room": c["a"]}


def pressure_frames(p: dict) -> dict[str, dict]:
    """The pressure hatches: the deck hatches (upright, on the floor of the upper room, leaf swinging down) and the two exterior
    hatches (top: inverted under the ceiling; bottom: upright on the bay floor), each scaled to its opening's diameter."""
    o, rooms = p["openings"], p["compartments"]
    out: dict[str, dict] = {}
    d_deck = o["hatch_diameter_m"] * o["deck_hatch_scale"]
    d_wall = o["hatch_diameter_m"] * o["wall_hatch_scale"]
    for cid, c in p["connections"].items():
        if c["kind"] == "deck_hatch":
            x, y, z = c["at"]
            out[cid] = {"centre": (x, y + p["envelope"]["deck_slab_m"] / 2, z), "x": (1.0, 0.0, 0.0), "y": (0.0, 1.0, 0.0), "z": (0.0, 0.0, 1.0),
                        "d": d_deck, "room": c["a"]}
    for hid, h in p["exterior_hatches"].items():
        x, y, z = h["at"]
        r = rooms[h["compartment"]]
        if h["axis"][1] > 0:
            out[hid] = {"centre": (x, r[3], z), "x": (1.0, 0.0, 0.0), "y": (0.0, 0.0, 1.0), "z": (0.0, -1.0, 0.0), "d": d_wall, "room": h["compartment"]}
        else:
            out[hid] = {"centre": (x, r[2], z), "x": (1.0, 0.0, 0.0), "y": (0.0, 1.0, 0.0), "z": (0.0, 0.0, 1.0), "d": d_wall, "room": h["compartment"]}
    return out


def ladder_placements(p: dict) -> dict[str, dict]:
    """Where the `ladder` part stands at each ladder connection: its foot on the lower room's floor, its rails inside the deck
    hatch's round on the +Z side, facing -Z (the climber's line is the hatch's centre), climbing the nearest whole number of
    rungs to the upper floor. The ladder is free-standing here: neither deck has a wall on its wall plane."""
    lad = scene_module("ladder")
    rooms, out = p["compartments"], {}
    for cid, c in p["connections"].items():
        if c["kind"] != "ladder":
            continue
        x, _, z = c["at"]
        y0, rise = rooms[c["b"]][2], rooms[c["a"]][2] - rooms[c["b"]][2]
        rungs = max(2, round(rise * 1000 / lad.PITCH))
        wall_z = z + LADDER_Z_OFF + (lad.RAIL_Z + lad.RAIL_D / 2) / 1000
        out[cid] = {"origin": (x, y0, wall_z), "rungs": rungs,
                    "step_off": (0.0, rise - rungs * lad.PITCH / 1000, LADDER_STEP_OFF_M)}
    return out


def station_blocks(p: dict) -> list[tuple[str, tuple[float, float, float, float, float, float], Solid]]:
    """(station id, its box in metres, the solid): a block on the footprint at each station's position, as high as its kind (less
    than the room)."""
    out = []
    for sid, st in p["stations"].items():
        x, y, z = st["at"]
        fz, fx = st["footprint"]
        r = p["compartments"][st["compartment"]]
        top = min(y + STATION_HEIGHT[st["kind"]], r[3] - 0.05)
        box_m = (x - fx / 2, x + fx / 2, y, top, z - fz / 2, z + fz / 2)
        out.append((sid, box_m, Solid(bx(*box_m), "interior_dark")))
    return out


def fitting_checks(p: dict, mass: bd.Shape, glass: bd.Shape, blocks: list, doors: dict, presses: dict) -> None:
    rooms, o = p["compartments"], p["openings"]
    eps = 0.001
    # each hatch sits in its opening: the opening's centre, the operator's room, and the hatch's clear opening is the opening
    for cid, f in doors.items():
        c = p["connections"][cid]
        cut = o["door_width_m"] * o["door_scale"], o["door_height_m"] * o["door_scale"]
        expect(abs(f["clear"][0] - cut[0]) < eps and abs(f["clear"][1] - cut[1]) < eps, f"{cid}: hatch clear opening differs from the door opening")
        expect(abs(f["scale"][0] * CAPSULE_CLEAR[0] - cut[0]) < eps and abs(f["scale"][1] * CAPSULE_CLEAR[1] - cut[1]) < eps, f"{cid}: scale does not fit the opening")
        cx, cy, cz = f["centre"]
        r = rooms[f["room"]]
        expect(r[0] - eps <= cx <= r[1] + eps and r[4] - eps <= cz <= r[5] + eps, f"{cid}: hatch is not on the face of its room")
        expect(abs(cy - (c["at"][1] + cut[1] / 2)) < eps, f"{cid}: hatch is not centred on the opening's height")
        on_wall = (abs(cx - r[0]) < eps or abs(cx - r[1]) < eps) if abs(f["z"][0]) > 0.5 else (abs(cz - r[4]) < eps or abs(cz - r[5]) < eps)
        expect(on_wall, f"{cid}: hatch is not on its room's wall plane")
    for hid, f in presses.items():
        cx, cy, cz = f["centre"]
        r = rooms[f["room"]]
        expect(r[0] - eps <= cx <= r[1] + eps and r[4] - eps <= cz <= r[5] + eps, f"{hid}: hatch is outside its room in plan")
        if hid in p["exterior_hatches"]:
            h = p["exterior_hatches"][hid]
            expect(abs(cx - h["at"][0]) < eps and abs(cz - h["at"][2]) < eps, f"{hid}: hatch is off the program's position")
            expect(abs(cy - (r[3] if h["axis"][1] > 0 else r[2])) < eps, f"{hid}: hatch is not on its room's ceiling or floor")
            expect(abs(f["d"] - o["hatch_diameter_m"] * o["wall_hatch_scale"]) < eps, f"{hid}: hatch is not the exterior opening's size")
        else:
            c = p["connections"][hid]
            expect(abs(cx - c["at"][0]) < eps and abs(cz - c["at"][2]) < eps, f"{hid}: hatch is off the program's position")
            expect(abs(cy - (rooms[c["a"]][2] - p["envelope"]["deck_slab_m"] / 2)) < 0.11, f"{hid}: hatch is not on the deck's slab")
        expect(f["d"] >= 2 * PLAYER_RADIUS_MM / 1000, f"{hid}: hatch opening is too narrow for the player capsule")
    # the chin bubble spans the cockpit's full height, width and length, and does not overlap the shell
    c = rooms["cockpit"]
    lo, hi = bbox_mm(glass)
    expect(lo[1] <= mm(c[2]) + 1 and hi[1] >= mm(c[3]) - 1, f"the chin bubble spans y {lo[1]:.0f} to {hi[1]:.0f} mm; the cockpit is {mm(c[2]):.0f} to {mm(c[3]):.0f}")
    expect(lo[0] <= mm(c[0]) + 1 and hi[0] >= mm(c[1]) - 1, "the chin bubble is narrower than the cockpit")
    expect(lo[2] <= mm(c[4]) + 1, "the chin bubble does not reach the cockpit's front")
    expect(hi[1] <= mm(p["envelope"]["top_y_m"]) + 1 and lo[1] >= mm(p["envelope"]["bottom_y_m"]) - 1, "the chin bubble leaves the hull envelope")
    expect(vol(glass, mass) < 1.0, "the chin bubble overlaps the shell")
    # each block is inside its room
    for sid, b, _ in blocks:
        r = rooms[p["stations"][sid]["compartment"]]
        expect(r[0] - eps <= b[0] and b[1] <= r[1] + eps and r[4] - eps <= b[4] and b[5] <= r[5] + eps and r[2] - eps <= b[2] and b[3] <= r[3] + eps,
               f"the placeholder for {sid} is not inside {p['stations'][sid]['compartment']}")


def anchors(p: dict) -> dict[str, tuple[float, float, float]]:
    out = {f"room_{k}": ((r[0] + r[1]) / 2, r[2], (r[4] + r[5]) / 2) for k, r in p["compartments"].items()}
    out.update({k: tuple(c["at"]) for k, c in p["connections"].items()})
    out.update({k: tuple(h["at"]) for k, h in p["exterior_hatches"].items()})
    return out


def cameras() -> list[dict]:
    return [
        {"name": "outside_three_quarter", "pos": [-12.0, 6.0, -12.0], "look_at": [0.0, -0.2, 0.0], "fov": 42.0, "light": "sea", "reach": 40},
        {"name": "outside_top", "pos": [0.0, 16.0, 0.5], "look_at": [0.0, 0.0, 0.0], "fov": 42.0, "light": "sea", "reach": 40},
        {"name": "upper_deck_forward", "pos": [0.0, 1.6, 1.3], "look_at": [0.0, 1.4, -4.3], "fov": 80.0, "light": "white"},
        {"name": "lower_deck_forward", "pos": [0.0, -0.1, 1.7], "look_at": [0.0, -0.5, -3.5], "fov": 80.0, "light": "white"},
        {"name": "lower_deck_aft", "pos": [0.0, -0.2, -3.9], "look_at": [0.0, -0.5, 2.0], "fov": 80.0, "light": "white"},
        {"name": "wing_port", "pos": [1.2, -0.2, -0.5], "look_at": [-5.2, -0.6, -0.5], "fov": 75.0, "light": "white"},
        {"name": "engineering", "pos": [0.0, -0.1, 0.8], "look_at": [0.0, 0.2, 6.0], "fov": 80.0, "light": "white"},
        {"name": "cockpit", "pos": [0.0, 1.7, -2.6], "look_at": [0.0, 1.4, -6.2], "fov": 80.0, "light": "white"},
    ]


def build() -> dict:
    p = load()
    mass, cavities, probes, glass = shell(p)
    check(p, mass, cavities, probes)
    doors = {cid: door_frame(p, {**c, "axis": None}) for cid, c in p["connections"].items() if c["kind"] == "door"}
    presses = pressure_frames(p)
    blocks = station_blocks(p)
    fitting_checks(p, mass, glass, blocks, doors, presses)
    d = out_dir(GROUP, SLUG)
    rep = export_solids_glb([Solid(mass, "interior_panel")], d / f"{SLUG}.glb", "HeavyGreyBox")
    fit = export_solids_glb([Solid(glass, "glass")] + [b[2] for b in blocks], d / f"{SLUG}_fittings.glb", "Fittings")
    s = Scene("HeavyGreyBox")
    s.node("Shell", instance=rep["glb"])
    s.node("Fittings", instance=fit["glb"])
    capsule = scene_path("capsule_wall_hatch")
    pressure = scene_path("pressure_hatch")
    for cid, f in doors.items():
        sx, sy, sz = f["scale"]
        s.node(f"hatch_{cid}", instance=capsule, props={"transform": Xform.frame(
            tuple(sx * v for v in f["x"]), (0.0, sy, 0.0), tuple(sz * v for v in f["z"]), f["centre"])})
    for hid, f in presses.items():
        k = f["d"] / PRESSURE_CLEAR
        s.node(f"hatch_{hid}", instance=pressure, props={"transform": Xform.frame(
            tuple(k * v for v in f["x"]), tuple(k * v for v in f["y"]), tuple(k * v for v in f["z"]), f["centre"])})
    for cid, f in ladder_placements(p).items():   # turned half a turn about Y: the part stands out along its own +Z
        s.node(f"climb_{cid}", instance=scene_path("ladder"), props={
            "transform": Xform.frame((-1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, -1.0), f["origin"]),
            "rungs": f["rungs"], "rails_above": LADDER_RAILS_ABOVE, "step_off": f["step_off"]})
    for sid, st in p["stations"].items():
        s.node(f"station_{sid}", type_="Marker3D", props={"transform": Xform(origin=tuple(st["at"]))})
    for name, pos in anchors(p).items():
        s.node(name, type_="Marker3D", props={"transform": Xform(origin=pos)})
    s.write(d / f"{SLUG}.tscn")
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cameras(), indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
    env = p["envelope"]
    write_entry(GROUP, SLUG, {
        "kind": "hull",
        "summary": "Heavy sub interior grey box: the hull shell of the heavy program (13 m body, 11 m span, 0.2 m wall) with two decks, "
                   "the bulkheads, a watertight-door opening at every wall boundary and a deck-hatch opening at every slab boundary, and the "
                   "round top and bottom hatches. Fitted with a capsule wall hatch in every door, a pressure hatch in every deck hatch and the "
                   "top and bottom hatches, the ladder part between the decks (climbable), the full-height glass chin bubble over the cockpit and a placeholder block at "
                   "every station; anchors for rooms, connections and stations.",
        "tags": ["heavy", "sub", "hull", "grey box", "interior", "shell", "compartments", "bulkhead", "doors", "hatches", "ladders", "chin bubble", "glass", "stations"],
        "uses": USES,
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": None},
        "anchors": sorted(list(anchors(p)) + [f"station_{k}" for k in p["stations"]]),
        "program": "assets/models/vehicles/heavy/program.yaml",
        "mount": "sub-local frame of the program: bow toward -Z, +X starboard, Y up, origin at the hull's centre; metres",
        "size_m": [env["wingspan_m"], env["height_m"], env["length_m"]],
        "triangles": rep["triangles"] + fit["triangles"],
    })
    return {"slug": SLUG, "triangles": rep["triangles"] + fit["triangles"]}
