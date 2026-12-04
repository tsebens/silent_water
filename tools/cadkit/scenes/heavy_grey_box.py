"""heavy_grey_box: the heavy sub's interior shell, a grey box built from `assets/models/vehicles/heavy/program.yaml` (M30.2, #2177;
concept #2166, program #2176).

The hull envelope with its wall, the two decks, the bulkheads, an opening at every boundary of the program's door graph
(a watertight door through a wall, a deck hatch through a slab), and the two round exterior hatches. No fittings: stations,
seats, doors and ladders are placed on this shell by later arcs. One mass of one palette role, so the layout reads as
separate rooms when walked.

How it is made: every compartment's interior box is grown by the hull wall (0.2 m) and the boxes are joined with the
main body's fill, clipped to the envelope box; the interiors are then cut out, and the openings. Where the program leaves
less than the wall between two rooms or to the roof or keel, the program's own gap is the wall (the cockpit door's wall is
0.1 m, the roof and keel are 0.1 m). The chin bubble, the profile's taper and the wings' shape are the look arcs' work: this
is a rectilinear shell whose rooms and openings are the program's.

Frame (the program's, `vehicles` group): sub-local, bow toward -Z, +X starboard, Y up, origin at the hull's centre. Built in
millimetres; the scene is in metres. Anchors (Marker3D): one per compartment at its floor centre (`room_<id>`), one per
connection (`door_...`, `deck_hatch_...`, `ladder_...`) and the exterior hatches, all taken from the program.
"""
import json
import math
from pathlib import Path

import build123d as bd
import yaml

from cadkit.library import note, out_dir, res, write_entry, REPO
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "heavy_grey_box", "vehicles"
USES: list[str] = []

PROGRAM = REPO / "assets" / "models" / "vehicles" / "heavy" / "program.yaml"
PLAYER_RADIUS_MM, PLAYER_HEIGHT_MM = 300.0, 1750.0      # src/player/player.tscn: the capsule
EPS = 2.0                                               # probe margin, mm
HATCH_SIDES = 16                                        # round openings are prisms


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


def shell(p: dict) -> tuple[bd.Shape, dict[str, bd.Shape], list[tuple[str, dict, bd.Shape]]]:
    """(the shell solid, the cavity of each room, [(connection id, connection, its probe)])."""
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
    cavities = {k: bx(*r) for k, r in rooms.items()}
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
    return mass, cavities, probes


def check(p: dict, mass: bd.Shape, cavities: dict, probes: list) -> None:
    env, clr, o = p["envelope"], p["clearances"], p["openings"]
    rooms = p["compartments"]
    # envelope: the program's length and wingspan, within the program's height
    lo, hi = bbox_mm(mass)
    expect(abs((hi[0] - lo[0]) - mm(env["wingspan_m"])) <= 50, f"wingspan {hi[0]-lo[0]:.0f} mm; the program's is {mm(env['wingspan_m']):.0f}")
    expect(abs(lo[2] + mm(env["length_m"]) / 2) <= 250 and hi[2] <= mm(env["length_m"]) / 2 + 1, f"hull runs z {lo[2]:.0f} to {hi[2]:.0f} mm; the program's body is {mm(env['length_m']):.0f} long")
    expect(lo[1] >= mm(env["bottom_y_m"]) - 1 and hi[1] <= mm(env["top_y_m"]) + 1, "hull stays inside the program's keel and top")
    # wall: 0.2 m at the bow, the flanks and the stern (the roof and keel are the program's gap, see the module note)
    for room, side, edge in (("cockpit", "bow", (-1, 4)), ("wing_port", "port tip", (-1, 0)), ("wing_starboard", "starboard tip", (1, 1)),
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
    mass, cavities, probes = shell(p)
    check(p, mass, cavities, probes)
    d = out_dir(GROUP, SLUG)
    rep = export_solids_glb([Solid(mass, "interior_panel")], d / f"{SLUG}.glb", "HeavyGreyBox")
    s = Scene("HeavyGreyBox")
    s.node("Shell", instance=rep["glb"])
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
                   "round top and bottom hatches. One mass, no fittings; anchors for rooms and connections.",
        "tags": ["heavy", "sub", "hull", "grey box", "interior", "shell", "compartments", "bulkhead", "doors"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": None},
        "anchors": sorted(anchors(p)),
        "program": "assets/models/vehicles/heavy/program.yaml",
        "mount": "sub-local frame of the program: bow toward -Z, +X starboard, Y up, origin at the hull's centre; metres",
        "size_m": [env["wingspan_m"], env["height_m"], env["length_m"]],
        "triangles": rep["triangles"],
    })
    return {"slug": SLUG, "triangles": rep["triangles"]}
