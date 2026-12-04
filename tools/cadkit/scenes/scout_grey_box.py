"""scout_grey_box: the scout's interior shell, a grey box built from `assets/models/vehicles/scout/program.yaml` (M29.14, #2187;
concept #2185, program #2186). Follows the shape of heavy_grey_box (M30.2, #2177).

The lofted hull envelope with its wall, both level floors, the bulkheads between rooms, the ladder shaft's walls from the
roof hatch to the bottom hatch, and an opening at every connection of the program: a door from the cockpit to the lower
forward room, a hatch from the shaft into each of the four rooms around it, and the round roof and bottom hatches. No
fittings. One mass of one palette role, so the layout reads as separate rooms when walked.

How it is made: the envelope is the program's profile lofted through superellipse sections (as the hull shell scene does, but as
straight facets: a grey box, and the booleans stay sound), joined with every room's box grown by the hull wall (0.1 m) and filled
solid. The rooms and the shaft are then cut out as the program's own boxes, so floors are flat at the program's levels and the
walls, floors and bulkheads are what is left between them. The program's rooms touch the shaft and the cockpit's wall with no
gap, so the wall is taken from the lower-priority side: the cockpit first, then the shaft, then the rooms. The tail is not walked
and stays solid.

Where the program's rooms go past the profile (the cockpit and the lower forward room under the dome, whose floors are lower than
the belly rises there; the lower corners of the stern rooms), the shell follows the rooms, as the heavy grey box does: the rooms
and openings are the program's, the exterior is the hull shell scene's. The cockpit door is cut from the lower forward room's
floor; the cockpit's own floor (the program's seat floor) is a step up behind it, for the fittings arcs to settle.

Frame (the program's, `vehicles` group): sub-local, bow toward -Z, +X starboard, Y up, origin at the hull's centre. Built in
millimetres; the scene is in metres. Anchors (Marker3D): one per room at its floor centre (`room_<id>`), one per connection
(`door_...`, `hatch_...`), the shaft base and the roof and bottom hatches.
"""
import json
import math

import build123d as bd
import yaml

from cadkit.library import REPO, note, out_dir, res, write_entry
from cadkit.solids import Solid, bbox_mm, expect, export_solids_glb
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "scout_grey_box", "vehicles"
USES: list[str] = []
PROGRAM = REPO / "assets/models/vehicles/scout/program.yaml"
PLAYER_RADIUS_MM, PLAYER_HEIGHT_MM = 300.0, 1750.0      # src/player/player.tscn: the capsule
SEG = 36                                                # points round a hull section
HATCH_SIDES = 16                                        # round openings are prisms
EPS = 2.0                                               # probe margin, mm
WALK_ROOMS = ("lower_forward", "upper_forward", "upper_stern", "lower_stern")
SHAFT_HATCH_Z = {"lower_forward": -1, "upper_forward": -1, "upper_stern": 1, "lower_stern": 1}   # which side of the shaft


def load() -> dict:
    return yaml.safe_load(PROGRAM.read_text())


def mm(v: float) -> float:
    return v * 1000.0


def bx(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float) -> bd.Shape:
    """A box from metre bounds (program units), as a solid in mm."""
    b = bd.Box(mm(x1 - x0), mm(y1 - y0), mm(z1 - z0), align=(bd.Align.MIN,) * 3)
    return b.moved(bd.Location((mm(x0), mm(y0), mm(z0))))


def column(x: float, z: float, y0: float, y1: float, flat_to_flat_m: float) -> bd.Shape:
    """A vertical prism of HATCH_SIDES sides, `flat_to_flat_m` across, from y0 to y1 (metres)."""
    r = mm(flat_to_flat_m) / 2 / math.cos(math.pi / HATCH_SIDES)
    # a polygonal prism, so the opening's width is the program's flat-to-flat width in every orientation
    pts = [(r * math.cos(2 * math.pi * k / HATCH_SIDES), r * math.sin(2 * math.pi * k / HATCH_SIDES)) for k in range(HATCH_SIDES)]
    with bd.BuildPart() as p:
        with bd.BuildSketch(bd.Plane.XY):
            with bd.BuildLine():
                bd.Polyline(*pts, close=True)
            bd.make_face()
        bd.extrude(amount=mm(y1 - y0))
    # the prism is built along +Z: stand it up along +Y, then move it into place
    solid = p.part.rotate(bd.Axis.X, -90)           # +Z -> +Y
    return solid.moved(bd.Location((mm(x), mm(y0), mm(z))))


def section(z: float, top: float, bot: float, hw: float, n: float, grow: float) -> bd.Wire:
    """A superellipse section in the plane at `z`, grown outward by `grow` all round."""
    cy, ry, rx = (top + bot) / 2, (top - bot) / 2 + grow, hw + grow
    pts = []
    for i in range(SEG):
        t = 2 * math.pi * i / SEG
        c, s = math.cos(t), math.sin(t)
        pts.append((rx * math.copysign(abs(c) ** (2 / n), c), cy + ry * math.copysign(abs(s) ** (2 / n), s), z))
    return bd.Wire.make_polygon([bd.Vector(*p) for p in pts], close=True)


SUB = 4                                                 # sections per profile interval: the facets follow a smooth profile


def profile_sections(p: dict) -> list[tuple[float, float, float, float]]:
    """The program's profile stations (z, top, bottom, half width), mm, with SUB - 1 sections between each pair on a
    Catmull-Rom curve through them, so the ruled loft is as near the smooth hull as its facets allow."""
    st = [tuple(1000.0 * float(v) for v in s) for s in p["profile"].values()]
    out = []
    for i in range(len(st) - 1):
        p0, p1, p2, p3 = st[max(i - 1, 0)], st[i], st[i + 1], st[min(i + 2, len(st) - 1)]
        for k in range(SUB):
            t = k / SUB
            row = []
            for j in range(4):
                m1 = 0.5 * (p2[j] - p0[j]) if i > 0 else p2[j] - p1[j]
                m2 = 0.5 * (p3[j] - p1[j]) if i < len(st) - 2 else p2[j] - p1[j]
                h = (2 * t**3 - 3 * t**2 + 1) * p1[j] + (t**3 - 2 * t**2 + t) * m1 + (-2 * t**3 + 3 * t**2) * p2[j] + (t**3 - t**2) * m2
                row.append(h)
            row[0] = p1[0] + t * (p2[0] - p1[0])
            out.append(tuple(row))
    out.append(st[-1])
    return out


def hull(p: dict, grow: float = 0.0) -> bd.Shape:
    n = float(p["envelope"]["section_exponent"])
    wires = [section(z, top, bot, hw, n, grow) for z, top, bot, hw in profile_sections(p)]
    return bd.Solid.make_loft(wires, ruled=True)


def vol(a: bd.Shape, b: bd.Shape) -> float:
    try:
        return float((a & b).volume)
    except Exception:
        return 0.0


def room_box(r: list) -> bd.Shape:
    """A room's box; the program's room is [level, x0, x1, y0, y1, z0, z1]."""
    return bx(*[float(v) for v in r[1:]])


def grown(r: list, g: float) -> bd.Shape:
    """A room's box grown by g metres on every side (the wall around it)."""
    v = [float(c) for c in r[1:]]
    return bx(v[0] - g, v[1] + g, v[2] - g, v[3] + g, v[4] - g, v[5] + g)


def shaft_room(p: dict) -> list:
    s = p["shaft"]
    return ["shaft", *s["x"], *s["y"], *s["z"]]


def carve(p: dict) -> tuple[bd.Shape, dict[str, bd.Shape]]:
    """(the shell with every room and the shaft carved, the cavity of each of them).

    The shell is the lofted hull plus each room's box grown by the wall (where a room's corner or floor goes past the profile,
    as the cockpit's and the lower forward room's do under the dome, the wall follows the room), filled solid; the rooms are cut
    out of it as the program's boxes, so floors are flat at the program's levels."""
    wall = float(p["envelope"]["wall_m"])
    rooms = {k: v for k, v in p["rooms"].items() if k != "tail"}
    rooms["shaft"] = shaft_room(p)
    cavities: dict[str, bd.Shape] = {}
    # priority: the cockpit, then the shaft, then the rest; each room loses the wall it would share with a higher one
    order = ["cockpit", "shaft"] + [k for k in rooms if k not in ("cockpit", "shaft")]
    for i, k in enumerate(order):
        cav = room_box(rooms[k])
        for higher in [h for h in order[:i] if h in ("cockpit", "shaft")]:
            cav = cav - grown(rooms[higher], wall)          # the wall it would share with a higher-priority room
        cavities[k] = cav
    mass = hull(p)
    for r in rooms.values():
        mass = mass + grown(r, wall)
    for cav in cavities.values():
        mass = mass - cav
    return mass, cavities


def connection_cut(p: dict, cid: str, c: list) -> tuple[bd.Shape, bd.Shape, tuple[float, float, float], str]:
    """(the cut, the probe, the anchor in metres, the wall's normal) of a connection. The cut is a rectangle through the wall
    on the program's room's side; the probe is the clear opening shrunk by EPS and extended a capsule's width each way."""
    rooms = p["rooms"]
    a, b, w, h = c
    wall = float(p["envelope"]["wall_m"])
    room = b if a == "shaft" else a                   # the shaft is the first end of its hatches; the cockpit is the door's first
    if cid.startswith("door"):
        z = float(rooms[a][6])                          # the cockpit's rear wall plane; the bulkhead is z to z + wall
        floor = float(rooms[b][3])                      # cut from the lower forward room's floor (the cockpit's is a step up behind it)
        cut = bx(-w / 2, w / 2, floor, floor + h, z, z + wall)
        probe = bx(-w / 2 + EPS / 1000, w / 2 - EPS / 1000, floor + EPS / 1000, floor + h - EPS / 1000, z + EPS / 1000, z + wall + 0.3)
        return cut, probe, (0.0, floor, z + wall / 2), "z"
    r = rooms[room]
    s = p["shaft"]
    side = SHAFT_HATCH_Z[room]
    z0 = float(s["z"][0]) if side < 0 else float(s["z"][1])
    floor = float(r[3])
    cx = (float(s["x"][0]) + float(s["x"][1])) / 2
    zs = sorted((z0 - wall * 1.2, z0 + wall * 1.2))
    cut = bx(cx - w / 2, cx + w / 2, floor, floor + h, zs[0] - wall, zs[1] + wall)
    zm = z0 + side * wall / 2
    probe = bx(cx - w / 2 + EPS / 1000, cx + w / 2 - EPS / 1000, floor + EPS / 1000, floor + h - EPS / 1000, zm - wall / 2 - 0.3, zm + wall / 2 + 0.3)
    return cut, probe, (cx, floor, zm), "z"


def exterior_cuts(p: dict) -> list[tuple[str, bd.Shape, bd.Shape]]:
    """(id, cut, probe) of the roof and bottom hatch openings: round, the scaled pressure hatch's diameter."""
    h, e = p["hatches"], p["envelope"]
    d = float(h["diameter_m"])
    wall = float(e["wall_m"])
    s = p["shaft"]
    out = []
    rx, rz = float(h["roof_hatch"][0]), float(h["roof_hatch"][2])
    out.append(("roof_hatch", column(rx, rz, float(s["y"][1]) - 0.05, float(e["top_y_m"]) + 0.4, d),
                column(rx, rz, float(s["y"][1]) - 0.05, float(e["top_y_m"]) + 0.3, d - 2 * EPS / 1000)))
    bx_, bz = float(h["belly_hatch"][0]), float(h["belly_hatch"][2])
    out.append(("belly_hatch", column(bx_, bz, float(e["belly_y_m"]) - 0.4, float(s["y"][0]) + 0.3, d),
                column(bx_, bz, float(e["belly_y_m"]) - 0.3, float(s["y"][0]) + 0.3, d - 2 * EPS / 1000)))
    return out


def shell(p: dict) -> tuple[bd.Shape, dict[str, bd.Shape], list[tuple[str, list, bd.Shape]], list[tuple[str, bd.Shape]]]:
    mass, cavities = carve(p)
    probes = []
    for cid, c in p["connections"].items():
        cut, probe, anchor, _ = connection_cut(p, cid, c)
        mass = mass - cut
        probes.append((cid, c, probe))
    ext = []
    for eid, cut, probe in exterior_cuts(p):
        mass = mass - cut
        ext.append((eid, probe))
    return mass, cavities, probes, ext


def check(p: dict, mass: bd.Shape, cavities: dict, probes: list, ext: list) -> None:
    env, clr = p["envelope"], p["clearances"]
    rooms = p["rooms"]
    lo, hi = bbox_mm(mass)
    expect(abs((hi[0] - lo[0]) - mm(env["width_m"])) <= 300, f"shell width {hi[0]-lo[0]:.0f} mm; the program's is {mm(env['width_m']):.0f}")
    expect(abs((hi[2] - lo[2]) - mm(env["length_m"])) <= 100, f"shell length {hi[2]-lo[2]:.0f} mm; the program's is {mm(env['length_m']):.0f}")
    expect(abs((hi[1] - lo[1]) - mm(env["belly_height_m"])) <= 200, f"shell height {hi[1]-lo[1]:.0f} mm; the program's is {mm(env['belly_height_m']):.0f}")
    # head clearance on each level: a column of the head clearance stands at every walked room's centre
    head = mm(clr["head_clear_m"])
    for room in WALK_ROOMS:
        r = rooms[room]
        cx, cz = mm((float(r[1]) + float(r[2])) / 2), mm((float(r[5]) + float(r[6])) / 2)
        floor = mm(float(r[3]))
        col = bd.Box(100, head - EPS, 100, align=(bd.Align.CENTER, bd.Align.MIN, bd.Align.CENTER)).moved(bd.Location((cx, floor + EPS, cz)))
        expect(vol(col, mass) < 1.0, f"{room}: a {head:.0f} mm column does not fit under its ceiling (the head clearance)")
        expect(vol(col, cavities[room]) > 0.99 * float(col.volume), f"{room}: the column at its centre is not inside the room")
    # openings: size, and nothing in the way
    for cid, c, probe in probes:
        _, _, w, h = c
        expect(mm(w) >= mm(clr["hatch_width_m"]) - 1e-6, f"{cid}: opening width {mm(w):.0f} mm is under the program's {mm(clr['hatch_width_m']):.0f}")
        expect(mm(h) >= mm(clr["hatch_height_m"]) - 1e-6, f"{cid}: opening height {mm(h):.0f} mm is under the program's {mm(clr['hatch_height_m']):.0f}")
        expect(mm(w) >= 2 * PLAYER_RADIUS_MM and mm(h) >= PLAYER_HEIGHT_MM, f"{cid}: the player capsule does not fit")
        expect(vol(probe, mass) < 1.0, f"opening {cid} is blocked in the built shell")
    d = mm(float(p["hatches"]["diameter_m"]))
    expect(d >= 2 * PLAYER_RADIUS_MM, "the round hatches are narrower than the player capsule")
    for eid, probe in ext:
        expect(vol(probe, mass) < 1.0, f"{eid} opening is blocked in the built shell")
    expect(mm(clr["aisle_min_m"]) >= 2 * PLAYER_RADIUS_MM, "the aisle minimum is narrower than the capsule")
    # the opening graph: the cavities each probe touches, from the geometry, are the program's pair
    found = set()
    for cid, c, probe in probes:
        box = probe.bounding_box()
        top = box.max.Y                                     # a band well inside the opening, clear of floors and curved hull faces
        reach = bd.Box(box.size.X - 40, 600, box.size.Z + 40, align=(bd.Align.CENTER,) * 3).moved(
            bd.Location((box.center().X, top - 700, box.center().Z)))
        touched = frozenset(k for k, cav in cavities.items() if vol(reach, cav) > 1.0)
        expect(touched == frozenset((c[0], c[1])), f"opening {cid} joins {sorted(touched)}; the program's is {c[0]} and {c[1]}")
        found.add(touched)
    want = {frozenset((c[0], c[1])) for c in p["connections"].values()}
    expect(found == want, f"the shell's openings join {sorted(map(sorted, found))}; the program's graph is {sorted(map(sorted, want))}")
    expect(frozenset(("shaft", "cockpit")) not in found, "there is an opening between the shaft and the cockpit")
    # aisles: each walked room has a lane of the aisle width, standing height, from its way in through the room's middle
    aisle = mm(clr["aisle_min_m"])
    for room in WALK_ROOMS:
        r = rooms[room]
        floor = mm(float(r[3]))
        z0, z1 = lane_z(rooms, room, float(env["wall_m"]))
        z0 = mm(z0)
        z1 = mm(z1)
        expect(z1 - z0 >= aisle, f"{room}: the aisle runs {z1 - z0:.0f} mm, under the aisle minimum {aisle:.0f}")
        cx = mm((float(r[1]) + float(r[2])) / 2)
        lane = bd.Box(aisle, PLAYER_HEIGHT_MM - 2 * EPS, z1 - z0,
                      align=(bd.Align.CENTER, bd.Align.MIN, bd.Align.MIN)).moved(bd.Location((cx, floor + EPS, z0)))
        free = vol(lane, mass)
        expect(free < 1.0, f"{room}: the {aisle:.0f} mm aisle along the room is blocked ({free / 1e6:.3f} dm3 in the way)")


def lane_z(rooms: dict, room: str, wall: float) -> tuple[float, float]:
    """The z range of a room's aisle, in metres: the room less a wall at each end, and less the cockpit's wall where the cockpit
    sits over the room's front (the upper forward room's front corner)."""
    r, ck = rooms[room], rooms["cockpit"]
    z0, z1 = float(r[5]) + wall, float(r[6]) - wall
    if float(r[3]) < float(ck[4]) + wall and float(r[5]) < float(ck[6]) + wall:
        z0 = max(z0, float(ck[6]) + wall)
    return z0, z1


def anchors(p: dict) -> dict[str, tuple[float, float, float]]:
    out = {}
    for k, r in p["rooms"].items():
        out[f"room_{k}"] = ((float(r[1]) + float(r[2])) / 2, float(r[3]), (float(r[5]) + float(r[6])) / 2)
    s = p["shaft"]
    out["shaft_base"] = ((float(s["x"][0]) + float(s["x"][1])) / 2, float(s["y"][0]), (float(s["z"][0]) + float(s["z"][1])) / 2)
    for cid, c in p["connections"].items():
        out[cid] = connection_cut(p, cid, c)[2]
    out["roof_hatch"] = tuple(float(v) for v in p["hatches"]["roof_hatch"])
    out["belly_hatch"] = tuple(float(v) for v in p["hatches"]["belly_hatch"])
    return out


def cameras() -> list[dict]:
    return [
        {"name": "outside_three_quarter", "pos": [9.0, 5.0, -11.0], "look_at": [0.0, 0.0, 0.0], "fov": 40.0, "light": "sea", "reach": 40},
        {"name": "outside_side", "pos": [18.0, 0.0, 0.0], "look_at": [0.0, 0.0, 0.0], "ortho": 10.0, "light": "sea", "reach": 40},
        {"name": "lower_forward", "pos": [0.0, -0.9, -2.2], "look_at": [0.0, -1.0, -0.9], "fov": 85.0, "light": "white"},
        {"name": "shaft_down", "pos": [0.0, 2.2, -0.3], "look_at": [0.0, -2.0, -0.3], "fov": 70.0, "light": "white"},
        {"name": "upper_forward", "pos": [0.0, 1.5, -1.1], "look_at": [0.0, 1.2, -2.9], "fov": 85.0, "light": "white"},
        {"name": "upper_stern", "pos": [0.0, 1.5, 0.4], "look_at": [0.0, 1.2, 2.0], "fov": 85.0, "light": "white"},
        {"name": "cockpit_door", "pos": [0.0, -0.9, -1.6], "look_at": [0.0, -0.8, -3.4], "fov": 80.0, "light": "white"},
    ]


def build() -> dict:
    p = load()
    mass, cavities, probes, ext = shell(p)
    check(p, mass, cavities, probes, ext)
    d = out_dir(GROUP, SLUG)
    rep = export_solids_glb([Solid(mass, "interior_panel")], d / f"{SLUG}.glb", "ScoutGreyBox")
    s = Scene("ScoutGreyBox")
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
        "summary": "Scout interior grey box: the hull shell of the scout program (8 m, 3 m wide, 4.6 m tall) with its two level floors, "
                   "bulkheads, ladder shaft walls, a door from the cockpit to the lower forward room, a hatch from the shaft into each "
                   "of the four rooms and the round roof and bottom hatches. One mass, no fittings; anchors for rooms and connections.",
        "tags": ["scout", "sub", "hull", "grey box", "interior", "shell", "rooms", "shaft", "hatches"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": None},
        "anchors": sorted(anchors(p)),
        "program": "assets/models/vehicles/scout/program.yaml",
        "mount": "sub-local frame of the program: bow toward -Z, +X starboard, Y up, origin at the hull's centre; metres",
        "size_m": [env["width_m"], env["belly_height_m"], env["length_m"]],
        "triangles": rep["triangles"],
    })
    return {"slug": SLUG, "triangles": rep["triangles"]}
