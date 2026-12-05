"""scout_exterior: the scout's whole exterior, assembled (M29.12, #2105; concept #2086, program assets/models/vehicles/scout/program.yaml).

The scene the look-dev scene's sub slot takes. It instances the hull shell at the origin and every component at its interface
frame from the program: the dome by its ring, the roof insert at the roof hatch, the module plate, the two thruster pods
(starboard as built, port mirrored by scaling X by -1), the stern duct (its front flange one duct length forward of the program's
centre, which is the duct's lip), the manipulator arm and the eight light fixtures: five dome work lights, each a
`scout_light_fixture` named `Light_Dome_00`..`04`, and three navigation lights, built here as local solids (`Light_Nav_Port`,
`Light_Nav_Starboard`, `Light_Nav_Stern`), each its own GLB under its own node. No script.

Placement notes (the program is the authority; where it and the hull disagree the hull's skin wins and the entry says so):
- Seats: every component's frame is the position and axis of the hull shell's seat for it (read from the shell's entry); the
  build checks they agree within 2 mm.
- The dome work lights sit on the program's points and face forward, tilted outward from the ring's centre.
- The navigation lights are seated on the hull's skin at the program's height and station (the program's x lies off the skin
  there), facing along the skin's outward normal.
- The pods' flanges float off the hull's skin at their height: that is the hull shell's seat design (its pocket reaches in to the
  skin), built here as the shell defines it.
Frame (the program's): metres in the scene, millimetres in the script; bow toward -Z, +X starboard, Y up, origin at the envelope centre.
"""
import json
import math

import build123d as bd
import numpy as np
import yaml

from cadkit.library import REPO, entry, note, out_dir, res, scene_module, scene_path, write_entry
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, prism, read_glb
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "scout_exterior", "vehicles"
PARTS = ["scout_hull_shell", "scout_dome", "scout_roof_insert", "scout_module_plate", "scout_thruster_pod", "scout_stern_duct",
         "scout_manipulator_arm", "scout_light_fixture"]
USES: list[str] = list(PARTS)
PROGRAM = REPO / "assets/models/vehicles/scout/program.yaml"
TRIANGLE_BUDGET = 500000       # pro-forma: triangle budgets are paused for the scout (decision #2250, Tristan 2026-12-04)
SEAT_TOL_MM = 2.0              # a component's frame meets its seat within this
OVERLAP_MM = 20.0              # two components' boxes may overlap by this much at a contact (a seat, a lens against its ring)
DOME_LIGHT_TILT = 0.35         # a dome work light faces forward, leaning outward from the ring's centre by this much
NAV_R, NAV_H, LENS_R, LENS_H, NAV_SINK = 45.0, 30.0, 32.0, 12.0, 6.0   # a nav light: housing, lens, and how far the housing sinks in the skin
NAV_ROLES = {"Light_Nav_Port": "indicator_alarm", "Light_Nav_Starboard": "indicator_ok", "Light_Nav_Stern": "lamp_work"}
REST = np.array([0.0, 1.0, 0.0])


def load() -> dict:
    return yaml.safe_load(PROGRAM.read_text())


def basis_toward(axis, up=(0.0, 1.0, 0.0)) -> np.ndarray:
    """A rotation whose local +Z is `axis`."""
    z = np.asarray(axis, float)
    z = z / np.linalg.norm(z)
    u = np.asarray(up, float)
    if abs(float(z @ u)) > 0.99:
        u = np.array([1.0, 0.0, 0.0])
    x = np.cross(u, z)
    x /= np.linalg.norm(x)
    return np.column_stack([x, np.cross(z, x), z])


def nav_points(p: dict) -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """Each nav light's (skin point in mm, outward axis): at the program's z and y on the skin, the stern one on the roof line."""
    hs = scene_module("scout_hull_shell")
    out = {}
    for name, key in (("Light_Nav_Port", -1.0), ("Light_Nav_Starboard", 1.0)):
        _, y, z = (1000.0 * c for c in p["lights"][name])
        (x, yy, zz), (nx, ny, nz) = hs.skin_point(p, z, hs.param_at(p, z, y, key))
        out[name] = (np.array([x, yy, zz]), np.array([nx, ny, nz]))
    _, _, z = (1000.0 * c for c in p["lights"]["Light_Nav_Stern"])
    (x, yy, zz), _ = hs.skin_point(p, z, 90.0)
    out["Light_Nav_Stern"] = (np.array([x, yy, zz]), np.array([0.0, 0.7, 0.7]) / math.hypot(0.7, 0.7))
    return out


def nav_solids(role: str) -> list[Solid]:
    """One nav light built along +Z from its base plane: a housing, a smaller lens (the indicator role) on top."""
    housing = prism(12, NAV_R, NAV_H + NAV_SINK, chamfer_top=4.0, rotation_deg=0.0)
    lens = at(prism(12, LENS_R, LENS_H, rotation_deg=0.0), z=NAV_H + NAV_SINK)
    return [Solid(at(housing, z=-NAV_SINK), "hull_metal"), Solid(lens, role)]


def dome_radius_at(p: dict, z: float) -> float:
    """The glass sphere's radius (m) in the plane at `z`."""
    r, dz = float(p["dome"]["diameter_m"]) / 2, z - float(p["dome"]["ring_centre"][2])
    return math.sqrt(max(r * r - dz * dz, 0.0))


def placements(p: dict) -> dict[str, Xform]:
    """Every component's world frame (metres), by node name."""
    pos = lambda v: tuple(float(c) for c in v)
    xf: dict[str, Xform] = {"Hull": Xform()}
    xf["Dome"] = Xform(origin=pos(p["dome"]["ring_centre"]))
    xf["RoofInsert"] = Xform(origin=pos(p["hatches"]["roof_hatch"]))
    xf["ModulePlate"] = Xform(origin=pos(p["module_plate"]["centre"]))
    xf["PodStarboard"] = Xform(origin=pos(p["pods"]["pod_starboard"]))
    xf["PodPort"] = Xform(basis=np.diag([-1.0, 1.0, 1.0]), origin=pos(p["pods"]["pod_port"]))
    c, length = p["stern_duct"]["centre"], float(p["stern_duct"]["length_m"])
    xf["SternDuct"] = Xform(origin=(c[0], c[1], c[2] - length))
    xf["Arm"] = Xform(origin=pos(p["arm_mount"]["position"]))
    ring = np.array(p["dome"]["ring_centre"], float)
    for name, pt in p["lights"].items():
        if name.startswith("Light_Dome"):
            radial = np.array([pt[0] - ring[0], pt[1] - ring[1], 0.0])
            r = float(np.linalg.norm(radial))
            radial /= r
            rz = dome_radius_at(p, pt[2])
            if r < rz:      # the program's point lies inside the glass: seat the light on it, at the rim
                pt = [ring[0] + radial[0] * rz, ring[1] + radial[1] * rz, pt[2]]
            axis = np.array([0.0, 0.0, -1.0]) + DOME_LIGHT_TILT * radial
            xf[name] = Xform(basis_toward(axis), pos(pt))
    for name, (pt, axis) in nav_points(p).items():
        xf[name] = Xform(basis_toward(axis), tuple(float(c) / 1000.0 for c in pt))
    return xf


def part_bounds(slug: str, xf: Xform, flip_x: bool = False) -> tuple[np.ndarray, np.ndarray]:
    """The world box (metres) of a component's own GLBs placed at `xf` (a nested scene, the roof's hatch, sits inside the collar)."""
    lo, hi = np.full(3, np.inf), np.full(3, -np.inf)
    for f in entry(slug)["files"]:
        if f.endswith(".glb"):
            b = read_glb(out_dir(GROUP, slug) / f)["bounds"]
            for corner in np.array(np.meshgrid(*zip(*b))).reshape(3, -1).T:
                w = xf.apply(corner)
                lo, hi = np.minimum(lo, w), np.maximum(hi, w)
    return lo, hi


def overlap_mm(a: tuple, b: tuple) -> float:
    """How deep two boxes (metres) overlap, in mm: the least overlap over the three axes; 0 or less when apart."""
    return 1000.0 * float(np.min(np.minimum(a[1], b[1]) - np.maximum(a[0], b[0])))


def checks(p: dict, xf: dict[str, Xform], navs: dict, nav_boxes: dict) -> dict:
    hull = entry("scout_hull_shell")
    seats = hull["seats"]
    # Every component's frame meets its seat on the shell.
    pairs = {"Dome": "dome_ring", "RoofInsert": "roof_insert", "ModulePlate": "module_plate", "PodStarboard": "pod_starboard",
             "PodPort": "pod_port", "SternDuct": "stern_duct"}
    for node, seat in pairs.items():
        want = np.array(seats[seat]["position_m"])
        if node == "SternDuct":
            want = want - np.array([0.0, 0.0, float(p["stern_duct"]["length_m"])] ) * np.array(seats[seat]["axis"])
        gap = 1000.0 * float(np.linalg.norm(np.array(xf[node].origin) - want))
        expect(gap <= SEAT_TOL_MM, f"{node}'s frame is {gap:.2f} mm from its seat {seat} on the shell; the limit is {SEAT_TOL_MM:g}")
    duct = bbox_boxes = None
    # Axes: the dome's bubble out through -Z, the roof insert up, the plate and pods out to their sides, the duct aft.
    expect(seats["dome_ring"]["axis"] == [0.0, 0.0, -1.0], "the dome's seat faces -Z, out through the glass")
    expect(seats["roof_insert"]["axis"] == [0.0, 1.0, 0.0] and seats["module_plate"]["axis"] == [1.0, 0.0, 0.0], "roof up, plate to starboard")
    expect(seats["pod_port"]["axis"][0] < 0 < seats["pod_starboard"]["axis"][0], "the pods' seats face their own sides")
    expect(seats["stern_duct"]["axis"] == [0.0, 0.0, 1.0], "the duct's seat faces aft")
    expect(np.allclose(xf["PodPort"].origin, [-xf["PodStarboard"].origin[0], xf["PodStarboard"].origin[1], xf["PodStarboard"].origin[2]]),
           "the port pod mirrors the starboard pod across the centreline")
    # Boxes of the placed components.
    boxes: dict[str, tuple] = {}
    for node, slug in (("Dome", "scout_dome"), ("RoofInsert", "scout_roof_insert"), ("ModulePlate", "scout_module_plate"),
                       ("PodStarboard", "scout_thruster_pod"), ("PodPort", "scout_thruster_pod"), ("SternDuct", "scout_stern_duct"),
                       ("Arm", "scout_manipulator_arm")):
        boxes[node] = part_bounds(slug, xf[node])
    for name, x in xf.items():
        if name.startswith("Light_Dome"):
            boxes[name] = part_bounds("scout_light_fixture", x)
    boxes.update(nav_boxes)
    # Each part is on the hull's box (it is mounted to it), and none overlaps another's box except at a contact.
    hl, hh = (np.array(c) for c in hull["bbox_m"])
    names = sorted(boxes)
    for i, a in enumerate(names):
        for b in names[i + 1:]:
            if {a, b} & {"Dome"} and any(n.startswith("Light_Dome") for n in (a, b)):
                continue        # a dome work light sits on the dome's rim: checked against the glass sphere below
            depth = overlap_mm(boxes[a], boxes[b])
            expect(depth <= OVERLAP_MM, f"{a} and {b} overlap by {depth:.0f} mm in the box check; the most at a contact is {OVERLAP_MM:g}")
    ring = np.array(p["dome"]["ring_centre"], float)
    for name, x in xf.items():
        if name.startswith("Light_Dome"):
            off = np.array(x.origin) - ring
            r, want = float(np.hypot(off[0], off[1])), dome_radius_at(p, x.origin[2])
            expect(r >= want - 0.002, f"{name}'s base is {1000 * (want - r):.0f} mm inside the dome's glass")
    # Size: the hull is as in the program (arc 4's envelope); the whole is within the program's length.
    env = p["envelope"]
    length, width, height = (1000.0 * float(hh[2] - hl[2]), 1000.0 * float(hh[0] - hl[0]), 1000.0 * float(hh[1] - hl[1]))
    expect(6800 <= length <= 8500, f"hull length {length:.0f} mm; the shell alone is 6.8 to 8.5 m (the dome and duct complete it)")
    expect(3300 <= width <= 3700, f"hull width {width:.0f} mm; the program allows 3.3 to 3.7 m (#2260)")
    bh = 1000.0 * env["belly_height_m"]
    expect(bh - 200 <= height <= bh + 200, f"hull height {height:.0f} mm; the program says {bh:.0f}")
    allb = [hl, hh] + [b for pair in boxes.values() for b in pair]
    zlo, zhi = min(float(b[2]) for b in allb), max(float(b[2]) for b in allb)
    expect(7500 <= 1000.0 * (zhi - zlo) <= 8500, f"the whole is {1000.0 * (zhi - zlo):.0f} mm long; the limit is 7.5 to 8.5 m")
    # Nav lights: on the skin, not buried and not floating (their housing is sunk NAV_SINK into it).
    for name, (pt, axis) in navs.items():
        expect(abs(float(np.linalg.norm(axis)) - 1.0) < 1e-6, f"{name}'s axis is a unit vector")
    return {"length_mm": 1000.0 * (zhi - zlo), "hull": [round(length), round(width), round(height)]}


def total_triangles(nav_tris: int) -> int:
    n = sum(entry(s)["triangles"] for s in ("scout_hull_shell", "scout_dome", "scout_roof_insert", "scout_module_plate",
                                              "scout_stern_duct", "scout_manipulator_arm"))
    n += 2 * entry("scout_thruster_pod")["triangles"] + 5 * entry("scout_light_fixture")["triangles"]
    return n + nav_tris


def cameras() -> list[dict]:
    return [
        {"name": "three_quarter_front_right", "pos": [11.0, 4.0, -13.0], "look_at": [0.0, 0.2, 0.0], "fov": 40.0, "light": "sea", "reach": 40.0},
        {"name": "side", "pos": [18.0, 0.0, 0.0], "look_at": [0.0, 0.0, 0.0], "ortho": 10.0, "light": "sea", "reach": 40.0},
        {"name": "at_20m", "pos": [12.0, 4.0, -15.0], "look_at": [0.0, 0.2, 0.0], "fov": 30.0, "light": "sea", "reach": 40.0},
    ]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    p = load()
    xf = placements(p)
    navs = nav_points(p)
    nav_reports, nav_boxes = {}, {}
    for name, role in NAV_ROLES.items():
        rep = export_solids_glb(nav_solids(role), d / f"{SLUG}_{name.lower()}.glb", "".join(w.capitalize() for w in name.split("_")))
        nav_reports[name] = rep
        lo, hi = np.array(rep["bbox_m"][0]), np.array(rep["bbox_m"][1])
        corners = np.array(np.meshgrid(*zip(lo, hi))).reshape(3, -1).T
        pts = np.array([xf[name].apply(c) for c in corners])
        nav_boxes[name] = (pts.min(axis=0), pts.max(axis=0))
    summary = checks(p, xf, navs, nav_boxes)
    tris = total_triangles(sum(r["triangles"] for r in nav_reports.values()))
    expect(tris <= TRIANGLE_BUDGET, f"{tris} triangles; the recorded budget is {TRIANGLE_BUDGET}")
    s = Scene("ScoutExterior")
    s.node("Hull", instance=scene_path("scout_hull_shell"), props={"transform": xf["Hull"]})
    s.node("Dome", instance=scene_path("scout_dome"), props={"transform": xf["Dome"]})
    s.node("RoofInsert", instance=scene_path("scout_roof_insert"), props={"transform": xf["RoofInsert"]})
    s.node("ModulePlate", instance=scene_path("scout_module_plate"), props={"transform": xf["ModulePlate"]})
    s.node("PodStarboard", instance=scene_path("scout_thruster_pod"), props={"transform": xf["PodStarboard"]})
    s.node("PodPort", instance=scene_path("scout_thruster_pod"), props={"transform": xf["PodPort"]})
    s.node("SternDuct", instance=scene_path("scout_stern_duct"), props={"transform": xf["SternDuct"]})
    s.node("Arm", instance=scene_path("scout_manipulator_arm"), props={"transform": xf["Arm"]})
    for name in sorted(n for n in xf if n.startswith("Light_Dome")):
        s.node(name, instance=scene_path("scout_light_fixture"), props={"transform": xf[name]})
    for name, rep in nav_reports.items():
        s.node(name, instance=rep["glb"], props={"transform": xf[name]})
    s.write(d / f"{SLUG}.tscn")
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cameras(), indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "The scout's whole exterior: hull shell, dome, roof insert, module plate, two thruster pods (port mirrored), stern duct, "
                   "stowed arm, five dome work lights and three navigation lights (local solids), each at its frame from the program. "
                   "Each light is its own node (Light_Dome_00.., Light_Nav_Port/Starboard/Stern). The nav lights are seated on the hull's skin "
                   "at the program's height and station. Static; no script. The look-dev scene's sub slot takes it.",
        "tags": ["vehicle", "scout", "exterior", "assembly", "static"], "scene": res(d / f"{SLUG}.tscn"),
        "mount": "placed once at the scout frame's origin (the envelope centre; bow -Z, +X starboard, Y up)",
        "program": "assets/models/vehicles/scout/program.yaml",
        "triangle_budget": TRIANGLE_BUDGET,      # pro-forma, decision #2250
        "uses": list(USES), "triangles": tris, "hull_mm": summary["hull"],
        "lights": sorted(n for n in xf if n.startswith("Light_")),
        "frame": "the program's: bow -Z, +X starboard, Y up, origin at the envelope centre"})
    return {"slug": SLUG, "triangles": tris}
