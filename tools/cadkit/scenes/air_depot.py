"""air_depot: the exterior of the Raindrop air depot (#927, concept #1051), built from its site program.

An unmanned site: a tank yard (two tall bottles in cradles on a plinth, a valve house with gauges and hand valves
facing the gantry side, a charger, the gas main overhead on its post) and, in front of it, the
docking gantry: four legs, an arm with the lit collar let into its underside, and the dry transfer chamber above.
`program.yaml` is authoritative for every position, size and anchor (cadkit.site.load).

The yard and the gantry are one baked structure, the works (#2425): a structure-kit program
(tools/structure_kit/structures/air_depot_works.kiln.js) built and baked by `structure.py build air_depot_works`. The
solids this script makes for them are its massing, used for the dock checks and never exported; the build fails if
the baked works' bounds leave the massing's by more than `WORKS_FIT`. `Exterior` holds the works as `Building`, beside
`Site`: the lit collar ring, and the work lights, which this script exports. The charger's power cable is not built (#2465): a gland on its
east face and a lead off the site, laid by the game (`cadkit.site_cables`). The valves are
`valve_wheel` and the gauges `gauge`, instanced at their service points with no wiring. No script: the dock, fill and
charge functions are anchors only.

Frame (millimetres in CAD, metres in Godot): the program's site frame, ground at Y=0, the front (where the sub comes
in) toward -Z. Nothing hangs below the arm's underside (Y=7.5 m), where the docked sub's hatch meets the collar.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit import facility_checks as fc
from cadkit import site as site_mod
from cadkit import site_cables
from cadkit.library import REPO, entry, note, out_dir, res, scene_path, write_entry
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, prism, read_glb
from cadkit.tscn import SName, Scene, Xform, rot_y

SLUG, GROUP = "air_depot", "facilities"
USES = ["valve_wheel", "gauge", "cable_gland"]
WORKS_SCENE = "res://assets/models/facilities/air_depot/works/air_depot_works.tscn"
WORKS_GLB = REPO / "assets" / "models" / "facilities" / "air_depot" / "works" / "air_depot_works.glb"
WORKS_FIT = 350.0                    # how far (mm) the baked works' bounds may differ from the massing's
SITE_PARTS = ("collar_ring", "work_light")     # the parts (by name prefix) the site GLB keeps
PROGRAM = REPO / "assets" / "models" / "facilities" / "air_depot" / "program.yaml"

# Parameters, millimetres.
CHAMFER = 80.0
BOTTLE_SIDES = 24
SHOULDER = 1700.0                    # the dome of a bottle: the top edge chamfered this much
CRADLE_R_EXTRA, CRADLE_H = 260.0, 420.0
STRAPS = ((1800.0, 130.0), (5200.0, 130.0))      # (height above the plinth deck, strap thickness)
BAND_Y, BAND_H, BAND_R_EXTRA = 3600.0, 900.0, 140.0
NECK_R, NECK_H, KNOB_W = 300.0, 380.0, 700.0
PLATE_T = 120.0                      # the dark instrument plates on the valve house face
FOOT_PAD, FOOT_H = 250.0, 300.0      # the footing under each leg
TIE_Y, TIE_H = 3500.0, 450.0         # low tie beams along each pair of legs
COLLAR_CLEAR = 1100.0                # the collar's clear diameter
HATCH = 750.0                        # the sub's dorsal hatch (sub_interior program: hatch_width_m)
TOWER = 1500.0                       # the tower fitting that stands in the collar
RING_IN, RING_OUT = 550.0, 595.0     # the lit ring lining the foot of the collar shaft (1.2 m square in the baked arm)
FIN_W, FIN_PITCH = 180.0, 1500.0     # the fascia ribs on the arm
VALVE_SCALE, VALVE_DX = 5.0, 800.0   # the hand valves are the main feature: the kit wheel (120 mm) at 5x (0.6 m), two of them
GAUGE_R, GAUGE_DX = 0.11, 400.0      # dial radius (m), and the spacing of the three gauges
# The dials read the group "depot_readouts", which nothing is in yet: they idle until the fill function exists.


def bx(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, ch: float = 0.0) -> bd.Shape:
    """A box from corner to corner (site frame, mm), edges chamfered."""
    b = bd.Box(x1 - x0, y1 - y0, z1 - z0).moved(bd.Location(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)))
    return bd.chamfer(b.edges(), ch) if ch > 0 else b


def cyl(x: float, z: float, r: float, y0: float, h: float, sides: int = 16, chamfer_top: float = 0.0) -> bd.Shape:
    """An upright prism standing on Y=y0 (radius to the corners)."""
    return at(prism(sides, r, h, chamfer_top=chamfer_top), x=x, y=y0, z=z, rx=-90.0)


def run(p0: tuple[float, float, float], axis: str, length: float, r: float, sides: int = 8) -> bd.Shape:
    """A horizontal pipe from p0 along +X or +Z."""
    s = prism(sides, r, length)
    return at(s, x=p0[0], y=p0[1], z=p0[2], ry=90.0) if axis == "x" else at(s, x=p0[0], y=p0[1], z=p0[2])


def mm(v: float) -> float:
    return v * 1000.0


def parts(site) -> dict:
    """Every solid of the exterior by name: {name: (shape, role)}."""
    el = site.els
    out: dict[str, tuple[bd.Shape, str]] = {}

    def put(name: str, shape: bd.Shape, role: str) -> None:
        out[name] = (shape, role)

    # The plinth.
    x0, x1, z0, z1 = (mm(v) for v in el["yard_plinth"].box)
    put("plinth", bx(x0, x1, 0.0, mm(el["yard_plinth"].height), z0, z1, 100.0), "concrete")

    # Two tall domed bottles in cradles.
    for i in ("w", "e"):
        t = el[f"tank_{i}"]
        cx, cz, r = mm(t.at[0]), mm(t.at[1]), mm(t.r)
        y0, h = mm(t.base), mm(t.height)
        put(f"bottle_{i}", cyl(cx, cz, r, y0, h, BOTTLE_SIDES, chamfer_top=SHOULDER), "creature_bone")
        put(f"cradle_{i}", cyl(cx, cz, r + CRADLE_R_EXTRA, y0, CRADLE_H, BOTTLE_SIDES), "concrete_dark")
        for k, (dy, th) in enumerate(STRAPS):
            put(f"strap_{i}{k}", cyl(cx, cz, r + 90.0, y0 + dy, th, BOTTLE_SIDES), "concrete_dark")
        put(f"band_{i}", cyl(cx, cz, r + BAND_R_EXTRA, y0 + BAND_Y, BAND_H, BOTTLE_SIDES), "concrete")
        put(f"neck_{i}", cyl(cx, cz, NECK_R, y0 + h - 60.0, NECK_H, 8), "infra_metal")
        put(f"knob_{i}", bx(cx - KNOB_W / 2, cx + KNOB_W / 2, y0 + h + NECK_H - 80.0, y0 + h + NECK_H + 90.0, cz - 90.0, cz + 90.0), "infra_metal")

    # The valve house: body, roof slab, the dark instrument plates, the charge switch.
    v = el["valve_house"]
    x0, x1, z0, z1 = (mm(c) for c in v.box)
    y0, y1 = mm(v.base), mm(v.top)
    put("valve_house", bx(x0, x1, y0, y1, z0, z1, CHAMFER), "infra_metal_light")
    put("valve_roof", bx(x0 - 150.0, x1 + 150.0, y1, y1 + 200.0, z0 - 150.0, z1 + 150.0, 40.0), "infra_metal")
    # One bolted station set in the wall: a frame, the dark plate, a hood with its lamp. Wheels below, small gauges above.
    sp = {q["id"]: q for q in site.p["service_points"]}
    cx = mm(sp["valve_panel"]["at"][0])
    fy0, fy1 = mm(sp["valve_panel"]["y"]) - 650.0, mm(sp["gauges"]["y"]) + 450.0
    put("station_frame", bx(cx - 1500.0, cx + 1500.0, fy0 - 100.0, fy1 + 100.0, z0 - 80.0, z0, 30.0), "concrete_dark")
    put("station_plate", bx(cx - 1300.0, cx + 1300.0, fy0, fy1, z0 - PLATE_T, z0 - 80.0), "trim_black")
    put("station_divider", bx(cx - 25.0, cx + 25.0, fy0, fy1, z0 - PLATE_T - 20.0, z0 - PLATE_T), "concrete_dark")
    put("station_hood", bx(cx - 1700.0, cx + 1700.0, fy1 + 130.0, fy1 + 330.0, z0 - 450.0, z0, 40.0), "infra_metal")
    put("station_hood_lamp", bx(cx - 1500.0, cx + 1500.0, fy1 + 90.0, fy1 + 130.0, z0 - 400.0, z0 - 60.0), "infra_lamp_amber")
    
    # The charger. Its power cable is laid by the game from a gland on its east face (build()).
    c = el["charger"]
    x0, x1, z0, z1 = (mm(q) for q in c.box)
    y0, y1 = mm(c.base), mm(c.top)
    put("charger", bx(x0, x1, y0, y1, z0, z1, CHAMFER), "infra_metal_light")
    put("charger_panel", bx(x0 + 400.0, x1 - 400.0, y0 + 500.0, y0 + 1600.0, z0 - PLATE_T, z0), "trim_black")
    put("charger_hood", bx(x0 + 250.0, x1 - 250.0, y0 + 1750.0, y0 + 1930.0, z0 - 400.0, z0, 30.0), "infra_metal")
    put("charger_hood_lamp", bx(x0 + 350.0, x1 - 350.0, y0 + 1710.0, y0 + 1750.0, z0 - 360.0, z0 - 40.0), "infra_lamp_amber")

    # The docking gantry: four legs with footings and ties, the arm with its ribs and lit collar ring.
    for name in ("leg_w_front", "leg_w_back", "leg_e_front", "leg_e_back"):
        e = el[name]
        x0, x1, z0, z1 = (mm(q) for q in e.box)
        put(name, bx(x0, x1, 0.0, mm(e.height), z0, z1, CHAMFER), "concrete")
        put(f"{name}_foot", bx(x0 - FOOT_PAD, x1 + FOOT_PAD, 0.0, FOOT_H, z0 - FOOT_PAD, z1 + FOOT_PAD, 100.0), "concrete_dark")
    for side in ("w", "e"):
        a, b = el[f"leg_{side}_front"], el[f"leg_{side}_back"]
        put(f"tie_{side}", bx(mm(a.box[0]), mm(a.box[1]), TIE_Y, TIE_Y + TIE_H, mm(a.box[3]), mm(b.box[2])), "concrete")

    arm = el["arm"]
    ax0, ax1, az0, az1 = (mm(q) for q in arm.box)
    ay0, ay1 = mm(arm.base), mm(arm.top)
    hole_x, hole_z = (mm(q) for q in site.p["sub_hover"]["dock"]["collar_at"])
    body = bx(ax0, ax1, ay0, ay1, az0, az1, CHAMFER)
    body = body - cyl(hole_x, hole_z, COLLAR_CLEAR / 2, ay0 - 10.0, ay1 - ay0 + 20.0, 24)
    put("arm", body, "concrete")
    put("collar_ring", cyl(hole_x, hole_z, RING_OUT, ay0 + 20.0, 80.0, 24) - cyl(hole_x, hole_z, RING_IN, ay0 + 10.0, 100.0, 24), "infra_lamp_amber")
    n = int((ax1 - ax0 - 1000.0) // FIN_PITCH)
    for k in range(n + 1):
        fx = ax0 + 500.0 + k * (ax1 - ax0 - 1000.0) / n
        put(f"fin_{k}", bx(fx - FIN_W / 2, fx + FIN_W / 2, ay0 + 350.0, ay1 - 250.0, az0 - 140.0, az0 + 10.0), "concrete_dark")
    put("arm_lip", bx(ax0 - 100.0, ax1 + 100.0, ay1, ay1 + 150.0, az0 - 100.0, az1 + 100.0), "concrete_dark")

    # The transfer chamber above the collar: a box with a ribbon window and a lit seam; the locker is a plain box inside.
    ch = el["chamber"]
    x0, x1, z0, z1 = (mm(q) for q in ch.box)
    y0, y1 = mm(ch.base) + 150.0, mm(ch.top)     # stands on the arm's lip
    put("chamber", bx(x0, x1, y0, y1, z0, z1, 100.0), "concrete")
    put("chamber_window", bx(x0 + 500.0, x1 - 500.0, y0 + 1700.0, y0 + 2000.0, z0 - 60.0, z0 + 10.0), "glass")
    put("chamber_seam", bx(x0 + 100.0, x1 - 100.0, y0, y0 + 100.0, z0 - 70.0, z0), "infra_lamp_amber")
    put("locker", bx(x0 + 600.0, x1 - 600.0, y0 + 300.0, y1 - 600.0, z0 + 700.0, z1 - 700.0), "infra_metal_light")

    # The gas main on its post, with the riser to the valve house.
    gm, post = el["gas_main"], el["main_post"]
    x0, x1, z0, z1 = (mm(q) for q in gm.box)
    y0, y1 = mm(gm.base), mm(gm.top)
    put("gas_main", bx(x0, x1, y0, y1, z0, z1, 250.0), "pipe_metal")
    for k, fz in enumerate((z0 + 300.0, (z0 + z1) / 2, z1 - 300.0)):
        put(f"main_flange_{k}", bx(x0 - 80.0, x1 + 80.0, y0 - 80.0, y1 + 80.0, fz - 60.0, fz + 60.0, 40.0), "infra_metal")
    rz = mm(v.box[2]) + 650.0
    put("riser", cyl(0.0, rz, 450.0, mm(v.top) + 200.0, y0 - mm(v.top) - 200.0 + 100.0, 12), "pipe_metal")
    px0, px1, pz0, pz1 = (mm(q) for q in post.box)
    put("main_post", bx(px0, px1, 0.0, mm(post.height), pz0, pz1, CHAMFER), "concrete")
    put("main_post_foot", bx(px0 - FOOT_PAD, px1 + FOOT_PAD, 0.0, FOOT_H, pz0 - FOOT_PAD, pz1 + FOOT_PAD, 100.0), "concrete_dark")
    put("main_cradle", bx(px0 - 300.0, px1 + 300.0, mm(post.height) - 120.0, mm(post.height), pz0 - 200.0, pz1 + 200.0), "infra_metal")

    # Work lights: a post with an amber lamp.
    for name in ("work_light_w", "work_light_e"):
        e = el[name]
        cx, cz, r = mm(e.at[0]), mm(e.at[1]), mm(e.r)
        put(name, cyl(cx, cz, r, 0.0, mm(e.height), 8), "infra_metal")
        put(f"{name}_foot", cyl(cx, cz, r * 2.2, 0.0, 200.0, 8), "concrete_dark")
        put(f"{name}_lamp", cyl(cx, cz, r * 1.5, mm(e.height), 300.0, 8, chamfer_top=60.0), "infra_lamp_amber")
    return out


def anchors(site) -> dict[str, tuple[float, float, float]]:
    """Anchor positions in metres, from the program."""
    el, sp = site.els, {s["id"]: s for s in site.p["service_points"]}
    front = el["valve_house"].box[2] - PLATE_T / 1000.0
    cfront = el["charger"].box[2] - PLATE_T / 1000.0
    cx, cz = site.p["sub_hover"]["dock"]["collar_at"]
    ch = el["chamber"]
    chx, chz = ch.centre()
    return {
        "arm": (cx, el["arm"].base, cz),
        "valve_panel": (sp["valve_panel"]["at"][0], sp["valve_panel"]["y"], front),
        "gauges": (sp["gauges"]["at"][0], sp["gauges"]["y"], front),
        "power_cell": (sp["power_cell"]["at"][0], sp["power_cell"]["y"], cfront),
        "chamber": (chx, ch.base + 0.5 * ch.height, chz),
        "charger": (*(el["charger"].centre()[0:1]), el["charger"].base + 0.5 * el["charger"].height, el["charger"].centre()[1]),
    }


def checks(site, p: dict) -> None:
    """Every constraint of the brief and the arc that geometry can express, measured on the solids."""
    s = {k: v[0] for k, v in p.items()}
    sub = site.p["site"]["sub"]
    # Grounded: the plinth, the legs and the post meet the seabed.
    fc.expect_grounded(s["plinth"], "yard plinth")
    legs = {n: s[n] for n in ("leg_w_front", "leg_w_back", "leg_e_front", "leg_e_back")}
    for n, shape in legs.items():
        fc.expect_grounded(shape, n)
    fc.expect_grounded(s["main_post"], "gas main post")
    for n in ("work_light_w", "work_light_e"):
        fc.expect_grounded(s[n], n)
    # The arm rests on its four legs; the gas main rests on its post.
    fc.expect_overhang_supported(s["arm"], "docking arm", legs)
    fc.expect_overhang_supported(s["gas_main"], "gas main", {"main_post": s["main_post"]})
    # The dock: the collar takes the hatch, the sub fits under the arm with its hatch on the collar, and comes in clear.
    hx, hz = (mm(q) for q in site.p["sub_hover"]["dock"]["collar_at"])
    hatch = (hx, mm(site.els["arm"].base), hz)
    fc.expect_collar_clear(COLLAR_CLEAR, HATCH)
    # What stands or hangs in the dock's air space: the gantry's legs, feet, ties and the work lights, never the yard.
    below = {n: shape for n, shape in s.items() if n.startswith(("leg_", "tie_", "work_light"))}
    heading = site.p["sub_hover"].get("heading", "x")
    fc.expect_dock_envelope(hatch, below, "docking arm", tower_mm=TOWER, collar_depth_mm=mm(site.els["arm"].height), heading=heading)
    ap = site.p["approach"]
    start = (mm(ap["from"][0]), hatch[1], mm(ap["from"][1]))
    fc.expect_clear_approach(start, hatch, below, "docking arm", heading=heading)
    # The keel of the docked sub stays 2 m above the seabed (hatch minus the hull height).
    expect(hatch[1] - mm(sub["height_m"]) >= mm(site.c["hover_clear_m"]), "docked sub's keel keeps its clearance above the seabed")
    # Nothing hangs below the arm's underside inside the collar column, and the ring is let into the arm.
    expect(bbox_mm(s["collar_ring"])[0][1] >= hatch[1], "the lit collar ring is let into the arm, not hanging below it")
    expect(bbox_mm(s["arm"])[0][1] >= hatch[1] - 1.0, "the arm's underside is flat at the collar height")
    # The program is the layout: every element sits where the program puts it.
    for pname, key in (("plinth", "yard_plinth"), ("valve_house", "valve_house"), ("charger", "charger"), ("arm", "arm")):
        lo, hi = bbox_mm(s[pname])
        e = site.els[key]
        x0, x1, z0, z1 = (mm(q) for q in e.box)
        expect(abs(lo[0] - x0) < 1.0 and abs(hi[0] - x1) < 1.0 and abs(lo[2] - z0) < 1.0 and abs(hi[2] - z1) < 1.0,
               f"{pname} fills its element's footprint in the program")
    for i in ("w", "e"):
        t = site.els[f"tank_{i}"]
        lo, hi = bbox_mm(s[f"bottle_{i}"])
        expect(abs(hi[1] - mm(t.top)) < 1.0 and abs(lo[1] - mm(t.base)) < 1.0, f"bottle {i} stands from its base to its top in the program")
        expect(hi[0] - lo[0] > 1.8 * mm(t.r), f"bottle {i} is as wide as its program radius")
    expect(abs(bbox_mm(s["chamber"])[1][1] - mm(site.els["chamber"].top)) < 1.0, "chamber top at the program's height")
    # Service points: the hand valves and gauges are clear of each other and inside their plates.
    expect(2 * (GAUGE_DX / 1000.0 + GAUGE_R * 1.12) <= 2.6, "the three gauges fit their plate")
    expect(VALVE_DX / 1000.0 + VALVE_SCALE * entry("valve_wheel")["footprint_mm"][1] / 2000.0 <= 1.3, "the two wheels fit their plate")
    expect(VALVE_DX / 1000.0 > VALVE_SCALE * entry("valve_wheel")["footprint_mm"][0] / 2000.0, "the two big hand valves do not overlap")
    expect(VALVE_SCALE * entry("valve_wheel")["footprint_mm"][1] / 1000.0 > 0.5, "the hand valves are big enough for a diver's glove")


def cameras(site) -> list[dict]:
    """The program's cameras, sea-lit, plus the plan view; vertical fov from the lens (36 mm film, a 16:10 shot)."""
    out = []
    for c in site.p["cameras"]:
        fov = math.degrees(2 * math.atan(18.0 / c["lens"] / 1.6))
        out.append({"name": c["id"], "pos": list(c["pos"]), "look_at": list(c["look"]), "fov": round(fov, 2), "light": "sea",
                    "reach": 100.0 if c["id"] != "diver_gauges" else 40.0})
    return out


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    site = site_mod.load(PROGRAM)
    p = parts(site)
    checks(site, p)
    solids = [Solid(shape, role) for name, (shape, role) in p.items() if name.startswith(SITE_PARTS)]
    rep = export_solids_glb(solids, d / f"{SLUG}_site.glb", "AirDepotSite")
    # The baked works stand where their massing does, within WORKS_FIT (they go below the seabed; the massing stops at it).
    built = read_glb(WORKS_GLB)
    boxes = [bbox_mm(shape) for name, (shape, _) in p.items() if not name.startswith(SITE_PARTS)]
    mlo, mhi = np.min([b[0] for b in boxes], axis=0), np.max([b[1] for b in boxes], axis=0)
    blo, bhi = (np.array(b) * 1000.0 for b in built["bounds"])
    for ax, name in enumerate("xyz"):
        lo_ok = blo[ax] <= mlo[ax] + WORKS_FIT if ax == 1 else abs(blo[ax] - mlo[ax]) <= WORKS_FIT
        expect(lo_ok and abs(bhi[ax] - mhi[ax]) <= WORKS_FIT,
               f"the baked works span {blo[ax]:.0f}..{bhi[ax]:.0f} mm in {name}; their massing spans {mlo[ax]:.0f}..{mhi[ax]:.0f}: "
               "rebuild them (structure.py build air_depot_works)")
    lo = [min(a, b) for a, b in zip(rep["bbox_m"][0], built["bounds"][0])]
    hi = [max(a, b) for a, b in zip(rep["bbox_m"][1], built["bounds"][1])]
    gland = entry("cable_gland")["sizes"]["field"]
    triangles = rep["triangles"] + sum(built["surfaces"].values()) + gland["triangles"]
    # The pad: the program's own report of the flat ground it needs.
    site.run()
    pad = site.pad
    expect(lo[0] >= pad[0] and hi[0] <= pad[1] and lo[2] >= pad[2] and hi[2] <= pad[3], "the exterior stands inside the program's pad")
    expect(lo[1] >= -0.45, "nothing deeper than the works' skirt under the seabed")

    s = Scene("AirDepot")
    s.node("Exterior")
    s.node("Building", parent="Exterior", instance=WORKS_SCENE)
    s.node("Site", parent="Exterior", instance=rep["glb"])
    # power_in (#2465): no cable is built. A gland on the charger's east face, where the program's cable starts, and a
    # lead from it off the site toward the program's next point; the game lays it over the yard plinth's top.
    power = next(c for c in site.p["cables"] if c["id"] == "power_in")
    ch, yard = site.els["charger"], site.els["yard_plinth"]
    gx, gz = ch.box[1], power["path"][0][1]
    expect(ch.box[2] + 0.3 <= gz <= ch.box[3] - 0.3, "power_in starts on the charger's east face")
    s.node("Gland_power_in", instance=gland["scene"], props={"transform": Xform(rot_y(90.0), (gx, ch.base, gz))})
    site_cables.lead(s, "power_in", "Gland_power_in", (gx + gland["cable_exit_mm"][2] / 1000.0, gz), (1.0, 0.0), tuple(power["path"][1]))
    site_cables.deck(s, "yard_plinth", *yard.box, yard.top)
    pos = anchors(site)
    south = Xform(basis=rot_y(180.0))
    for name, xyz in pos.items():
        faces = name in ("valve_panel", "gauges", "power_cell")
        s.node(name, type_="Marker3D", props={"transform": Xform(basis=south.basis if faces else np.eye(3), origin=xyz)})
    valve, gauge = scene_path("valve_wheel"), scene_path("gauge")
    for k, dx in enumerate((-VALVE_DX / 1000.0, VALVE_DX / 1000.0)):
        s.node(f"Valve{k}", parent="valve_panel", instance=valve,
               props={"transform": Xform(basis=np.eye(3) * VALVE_SCALE, origin=(dx, 0.0, 0.0))})
    for k, (dx, title, rd, lo_, hi_) in enumerate(((-GAUGE_DX, "O2", "o2", 0.0, 300.0), (0.0, "AIR", "air", 0.0, 300.0), (GAUGE_DX, "CHARGE", "charge", 0.0, 100.0))):
        s.node(f"Gauge{k}", parent="gauges", instance=gauge,
               props={"transform": Xform(origin=(dx / 1000.0, 0.0, 0.0)), "radius": GAUGE_R, "title": title,
                      "source_group": SName("depot_readouts"), "readout": SName(rd), "min_value": lo_, "max_value": hi_})
    s.write(d / f"{SLUG}.tscn")

    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cameras(site), indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")

    write_entry(GROUP, SLUG, {
        "kind": "facility",
        "summary": "Air depot site (unmanned), its yard and gantry one baked structure: two tall domed bottles in cradles on a plinth, a valve house with a bolted station (two big hand "
                   "valves under three small gauges, hooded lamp) facing the gantry, a charger with the gland of its power cable (laid by the game), the gas main overhead on its post, and the docking gantry "
                   "(four legs, arm, lit collar in the underside, transfer chamber above). Anchors only for dock, fill, reserves, power and charge.",
        "tags": ["facility", "air", "depot", "unmanned", "dock", "gantry", "bottles", "valves", "gauges", "charger"],
        "scene": res(d / f"{SLUG}.tscn"),
        "program": "assets/models/facilities/air_depot/program.yaml",
        "anchors": {n: "Marker3D at the program's " + n for n in pos},
        "instances": {"valve_panel": "valve_wheel x2 (5x scale)", "gauges": "gauge x3 (O2, AIR, CHARGE)"},
        "mount": "site frame: metres, ground at Y=0, the gantry and valve station toward -Z; needs the flat pad `cadkit site` reports",
        "frame": "the program's site frame: metres, ground at Y=0, the front toward -Z",
        "bounds_m": {"min": [round(c, 3) for c in lo], "max": [round(c, 3) for c in hi]},
        "triangles": triangles,
    })
    return {"slug": SLUG, "triangles": triangles}
