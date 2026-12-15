"""power_plant: a standalone power plant on the seabed network, an unmanned exterior site (M34.1 #2361, decision #2360,
program `program.yaml`). The building is the final model (concept v6, #2364; look #2373), modelled in kiln and baked
(`hall/`, built by `tools/kiln_spike/`: see its README); this script places it with the parts the network uses, and
checks the program against its own massing solids, which also give the collision boxes.

A ribbed concrete reactor hall half-sunk in the seabed, its containment drum and shallow dome and a vent stack (an amber
lamp band near its top) on the roof, a screened cooling-water intake on the east side and the warm outfall's mouth on the
west, and a low switchyard annex at the back, where two hub `cable_gland` instances take the plant's cables out. On the
hall's front, a heavy personnel hatch, the breaker hatch (an amber lamp per outgoing line) and a `readout_housing`; in front of it, the `cube_link` conduit and the shared
`dry_cube` on its plinth, where the sub docks on the roof saddle. A `marker_mast` stands on the hall's roof (its strobe
is the part's own node; the variant is the one whose height is the program's, roof to strobe top).
No cable runs or route markers: the network draws those. The layout is the program's (`cadkit.site.load`). Static; no
script; anchors only.

Frame (site, `facilities`): the program's, metres in the scene (millimetres in CAD), ground at Y=0, front toward -z, the
cables leaving toward +z. The exterior is the baked building (`hall/power_plant_hall.tscn`: hall, dome, stack, intake,
outfall, annex and both hatches, in concrete_wear materials) the access cube's baked plinth (`CubePlinth`, `cadkit.access_cube`, #2452)
and one generated GLB beside them (the cube's work light and the cube_link conduit). The massing solids below are not exported: they are the program's checks and the
collision boxes, and the building must stay within them (`HALL_FIT`).
Anchors: every service point by id (`plant_hatch`, `breaker_bay`, `readout`), `hall` (the roof's centre), `vault` (the
annex roof, where the network's hum sits, as on a junction), `sub_hover` (the docked keel), `sub_dock` (the cube's saddle
top) and `beacon`. The breaker hatch, readout and dock make it a node the runtime network treats like a junction.
"""
import json
import math

import build123d as bd

from cadkit import access_cube, library, site as cadsite
from cadkit.facility_checks import _hits, expect_clear_approach, expect_dock_envelope, expect_grounded, wall_heading_deg
from cadkit.library import entry, note, out_dir, res, scene_path, write_entry
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, prism, read_glb
from cadkit.tscn import Scene, Xform, rot_y

SLUG, GROUP = "power_plant", "facilities"
USES: list[str] = ["cable_gland", "marker_mast", "readout_housing", "dry_cube"]
PROGRAM = library.REPO / "assets" / "models" / "facilities" / SLUG / "program.yaml"
M = 1000.0

CAP_T, CAP_OVER = 250.0, 150.0              # the annex's roof cap and how far it overhangs
RIB_W, RIB_T = 500.0, 250.0                 # buttress ribs on the hall's long walls
RIB_PITCH = 4400.0                          # rib spacing along the long walls
DOME_RISE = 2400.0                          # the containment dome above its drum
FIN_T, FIN_H = 250.0, 500.0                 # fins under the roof's overhang: thickness, and depth below the slab
FIN_PITCH = 1500.0                          # fin spacing along each wall
DOME_RINGS = 4                              # frustums the dome is stacked from
STACK_BAND = 300.0                          # the amber lamp band on the stack, below its top lip
HATCH_W, HATCH_H = 1100.0, 1500.0           # the personnel hatch leaf
BAY_W, BAY_H = 1200.0, 900.0                # the breaker hatch leaf, as a junction's
LINE_LAMPS = 2                              # one lamp per outgoing line over the breaker hatch
FRAME = 120.0                               # the hatch's dark frame beyond the leaf
LEAF_OUT = 50.0                             # the leaf stands this far proud of the hall front
READOUT_DEPTH = 70.0                        # readout_housing's bezel depth: its outer plane stands this far out of the wall
FRONT_DEPTH = 1500.0                        # clear water in front of a service point
SCREEN_SLOTS = 4                            # screened mouths on the intake's outer face
DIVER_W, DIVER_H = 1000.0, 1900.0           # the column a diver needs between hall and cube
BUDGET = 60000
STROBE_CLEAR = 3000.0                       # the strobe stands at least this far above the roof, clear of the parapet
HALL_SCENE = "res://assets/models/facilities/power_plant/hall/power_plant_hall.tscn"
HALL_GLB = library.REPO / "assets" / "models" / "facilities" / SLUG / "hall" / "power_plant_hall.glb"
HALL_FIT = 400.0                            # how far (mm) the baked building's bounds may differ from the massing solids'


def bx(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float) -> bd.Shape:
    b = bd.Box(x1 - x0, y1 - y0, z1 - z0, align=(bd.Align.MIN, bd.Align.MIN, bd.Align.MIN))
    return b.moved(bd.Location((x0, y0, z0)))


def column(sides: int, r: float, y0: float, y1: float, x: float, z: float) -> bd.Shape:
    return at(at(prism(sides, r, y1 - y0, rotation_deg=0.0), rx=-90.0), x, y0, z)


def union(parts: list[bd.Shape]) -> bd.Shape:
    out = parts[0]
    for p in parts[1:]:
        out = out + p
    return out


def box_of(s, id_: str) -> tuple[float, float, float, float, float, float]:
    e = s.els[id_]
    x0, x1, z0, z1 = e.bounds()
    return x0 * M, x1 * M, e.base * M, e.top * M, z0 * M, z1 * M


def prog_box(s, id_: str) -> bd.Shape:
    return bx(*box_of(s, id_))


def capped(s, id_: str) -> tuple[bd.Shape, bd.Shape]:
    """(a half-sunk block with its overhanging roof cap, the body alone)."""
    x0, x1, y0, y1, z0, z1 = box_of(s, id_)
    t = min(CAP_T, (y1 - y0) / 6)
    o = min(CAP_OVER, t)
    body = bx(x0, x1, y0, y1 - t, z0, z1)
    cap = bx(x0 - o, x1 + o, y1 - t, y1, z0 - o, z1 + o)
    return body + cap, body


def hall_and_roof(s) -> tuple[bd.Shape, bd.Shape]:
    """(the hall's walls up to its roof slab, the slab overhanging them as the program draws it, and fins under the
    overhang from the walls to the slab's edge; the walls alone)."""
    x0, x1, y0, _, z0, z1 = box_of(s, "hall")
    rx0, rx1, ry0, ry1, rz0, rz1 = box_of(s, "roof")
    body = bx(x0, x1, y0, ry0, z0, z1)
    fins = []
    for k in range(int((x1 - x0) // FIN_PITCH) + 1):            # front and back walls
        x = min(max(x0 + k * FIN_PITCH + FIN_PITCH / 2, x0 + FIN_T), x1 - FIN_T)
        fins.append(bx(x - FIN_T / 2, x + FIN_T / 2, ry0 - FIN_H, ry0, rz0, z0))
        fins.append(bx(x - FIN_T / 2, x + FIN_T / 2, ry0 - FIN_H, ry0, z1, rz1))
    for k in range(int((z1 - z0) // FIN_PITCH) + 1):            # the two ends
        z = min(max(z0 + k * FIN_PITCH + FIN_PITCH / 2, z0 + FIN_T), z1 - FIN_T)
        fins.append(bx(rx0, x0, ry0 - FIN_H, ry0, z - FIN_T / 2, z + FIN_T / 2))
        fins.append(bx(x1, rx1, ry0 - FIN_H, ry0, z - FIN_T / 2, z + FIN_T / 2))
    return union([body, bx(rx0, rx1, ry0, ry1, rz0, rz1)] + fins), body


def hall_ribs(s) -> bd.Shape:
    """Buttress ribs up the hall's two long walls (front and back), clear of the hatch and the readout."""
    x0, x1, _, _, z0, z1 = box_of(s, "hall")
    top = box_of(s, "roof")[2] - FIN_H
    widths = {"plant_hatch": HATCH_W, "breaker_bay": BAY_W}
    keep = [(p["at"][0] * M, (widths.get(p["id"]) or p.get("size", [0.5])[0] * M) / 2 + FRAME + 300.0)
            for p in s.p["service_points"] if p["element"] == "hall"]
    ribs = []
    n = int((x1 - x0) // RIB_PITCH)
    for k in range(n + 1):
        x = x0 + (x1 - x0) * k / n
        x = min(max(x, x0 + RIB_W / 2), x1 - RIB_W / 2)
        ribs.append(bx(x - RIB_W / 2, x + RIB_W / 2, 0.0, top, z1, z1 + RIB_T))
        if all(abs(x - cx) > half + RIB_W / 2 for cx, half in keep):
            ribs.append(bx(x - RIB_W / 2, x + RIB_W / 2, 0.0, top, z0 - RIB_T, z0))
    return union(ribs)


def containment(s) -> bd.Shape:
    """The drum on the roof and a shallow dome over it: DOME_RINGS stacked frustums on a spherical cap through the drum's
    rim, rising DOME_RISE (low-poly by construction)."""
    e = s.els["containment"]
    x, z, r = e.at[0] * M, e.at[1] * M, e.r * M
    drum = column(24, r, e.base * M - 50.0, e.top * M, x, z)
    big = (r * r + DOME_RISE * DOME_RISE) / (2 * DOME_RISE)      # the cap's sphere: R = (r^2 + h^2) / 2h
    rings = []
    for k in range(DOME_RINGS):
        y0, y1 = DOME_RISE * k / DOME_RINGS, DOME_RISE * (k + 1) / DOME_RINGS
        r0 = math.sqrt(max(big * big - (big - DOME_RISE + y0) ** 2, 0.0))
        r1 = max(math.sqrt(max(big * big - (big - DOME_RISE + y1) ** 2, 0.0)), 200.0)
        cone = bd.Cone(r0, r1, y1 - y0, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN))
        rings.append(at(at(cone, rx=-90.0), x, e.top * M + y0, z))
    return union([drum] + rings)


def stack(s) -> tuple[bd.Shape, bd.Shape]:
    """(the vent stack with its top lip, the amber lamp band round it)."""
    e, lamp = s.els["vent_stack"], s.els["stack_lamp"]
    x, z = e.at[0] * M, e.at[1] * M
    shaft = column(16, e.r * M, e.base * M - 50.0, e.top * M, x, z)
    lip = column(16, e.r * M + 120.0, e.top * M - 250.0, e.top * M, x, z)
    band = column(16, lamp.r * M, lamp.base * M - STACK_BAND, lamp.base * M - STACK_BAND + lamp.height * M, x, z)
    return shaft + lip, band


def intake(s) -> tuple[bd.Shape, bd.Shape]:
    """(the intake block, the dark screened mouths on its outer (east) face)."""
    x0, x1, y0, y1, z0, z1 = box_of(s, "intake")
    block = bx(x0 - 60.0, x1, y0, y1, z0, z1)
    mouths = []
    span = (z1 - z0) - 2 * 300.0
    w = span / SCREEN_SLOTS - 200.0
    for k in range(SCREEN_SLOTS):
        zc = z0 + 300.0 + span * (k + 0.5) / SCREEN_SLOTS
        mouths.append(bx(x1, x1 + 40.0, 400.0, y1 - 500.0, zc - w / 2, zc + w / 2))
    return block, union(mouths)


def outfall(s) -> tuple[bd.Shape, bd.Shape]:
    """(the outfall block, its dark mouth on the outer (west) face)."""
    x0, x1, y0, y1, z0, z1 = box_of(s, "outfall")
    block = bx(x0, x1 + 60.0, y0, y1, z0, z1)
    mouth = bx(x0 - 40.0, x0, 350.0, y1 - 450.0, z0 + 500.0, z1 - 500.0)
    return block, mouth


def hatch_parts(s) -> dict[str, bd.Shape]:
    """The personnel hatch on the hall front: a dark frame, the leaf, its wheel bar and an amber lamp over it."""
    sp = next(p for p in s.p["service_points"] if p["id"] == "plant_hatch")
    x, y, z0 = sp["at"][0] * M, sp["y"] * M, box_of(s, "hall")[4]
    y = max(y, HATCH_H / 2 + FRAME + 50.0)
    frame = bx(x - HATCH_W / 2 - FRAME, x + HATCH_W / 2 + FRAME, y - HATCH_H / 2 - FRAME, y + HATCH_H / 2 + FRAME, z0 - 15.0, z0)
    leaf = bx(x - HATCH_W / 2, x + HATCH_W / 2, y - HATCH_H / 2, y + HATCH_H / 2, z0 - LEAF_OUT, z0 - 15.0)
    bar = bx(x - 300.0, x + 300.0, y - 40.0, y + 40.0, z0 - LEAF_OUT - 50.0, z0 - LEAF_OUT)
    lamp = bx(x - 120.0, x + 120.0, y + HATCH_H / 2 + FRAME + 80.0, y + HATCH_H / 2 + FRAME + 200.0, z0 - 40.0, z0)
    return {"frame": frame, "leaf": leaf, "bar": bar, "lamp": lamp, "y": y}


def breaker_hatch(s) -> dict[str, bd.Shape]:
    """The breaker hatch on the hall front, as a junction's: a dark frame, the leaf, its handle and an amber lamp per line."""
    sp = next(p for p in s.p["service_points"] if p["id"] == "breaker_bay")
    x, y, z0 = sp["at"][0] * M, sp["y"] * M, box_of(s, "hall")[4]
    frame = bx(x - BAY_W / 2 - FRAME, x + BAY_W / 2 + FRAME, y - BAY_H / 2 - FRAME, y + BAY_H / 2 + FRAME, z0 - 15.0, z0)
    leaf = bx(x - BAY_W / 2, x + BAY_W / 2, y - BAY_H / 2, y + BAY_H / 2, z0 - LEAF_OUT, z0 - 15.0)
    handle = bx(x + BAY_W / 2 - 280.0, x + BAY_W / 2 - 180.0, y - 250.0, y + 250.0, z0 - LEAF_OUT - 40.0, z0 - LEAF_OUT)
    lamps = []
    for k in range(LINE_LAMPS):
        lx = x + (k - (LINE_LAMPS - 1) / 2) * 300.0
        lamps.append(bx(lx - 80.0, lx + 80.0, y + BAY_H / 2 + FRAME + 70.0, y + BAY_H / 2 + FRAME + 190.0, z0 - 30.0, z0))
    return {"frame": frame, "leaf": leaf, "handle": handle, "lamps": union(lamps)}


def cube_plinth(s) -> bd.Shape:
    p = prog_box(s, "cube_plinth")
    return bd.chamfer(p.faces().sort_by(bd.Axis.Y)[-1].edges(), 80.0)


def work_light(s) -> tuple[bd.Shape, bd.Shape, bd.Shape]:
    e = s.els["cube_work_light"]
    x, z, top = e.at[0] * M, e.at[1] * M, e.top * M
    pole = column(8, e.r * M, e.base * M, top - 300.0, x, z)
    head = bx(x - 250.0, x + 250.0, top - 300.0, top, z - 200.0, z + 200.0)
    face = bx(x - 200.0, x + 200.0, top - 270.0, top - 40.0, z + 200.0, z + 225.0)
    return pole, head, face


def link_conduit(s, c: dict) -> bd.Shape:
    """From the hall's front face over the seabed to the cube plinth, up it and onto the plinth top to the chamber's face."""
    r = c["gauge_m"] * M / 2
    x = c["path"][0][0] * M
    hz = box_of(s, "hall")[4]
    pz0, pz1 = box_of(s, "cube_plinth")[4:6]
    chamber_z = box_of(s, "cube_chamber")[5]
    top = box_of(s, "cube_plinth")[3]
    run = bx(x - r, x + r, 0.0, 2 * r, pz1, hz + 20.0)
    rise = bx(x - r, x + r, 0.0, top + 2 * r, pz1 - 20.0, pz1 + 2 * r)
    over = bx(x - r, x + r, top, top + 2 * r, chamber_z - 20.0, pz1 + 2 * r)
    return union([run, rise, over])


def colliders(hall, roof, annex, dome, shaft, intake_block, outfall_block, plinth) -> list[tuple[str, bd.Shape]]:
    """The massing solids that get a collision box each, by node name: the hall's walls and its roof slab apart, so the
    water under the overhang stays open."""
    return [("Hall", hall), ("Roof", roof), ("Annex", annex), ("Containment", dome), ("Stack", shaft), ("Intake", intake_block),
            ("Outfall", outfall_block), ("Plinth", plinth)]


def cameras(s) -> list[dict]:
    out = []
    for c in s.p["cameras"]:
        hf = math.atan(18.0 / c["lens"])
        fov = math.degrees(2 * math.atan(math.tan(hf) * 9.0 / 16.0))
        out.append({"name": c["id"], "pos": c["pos"], "look_at": c["look"], "fov": round(fov, 1), "light": "sea",
                    "reach": 100 if c["id"] in ("approach", "three_quarter", "overview", "docked") else 60})
    return out


def build() -> dict:
    s = cadsite.load(PROGRAM)
    failed, _ = cadsite.check(s)
    expect(not failed, "the site program no longer checks clean: " + "; ".join(failed))
    d = out_dir(GROUP, SLUG)
    gland, mast_e, readout = (entry(k) for k in ("cable_gland", "marker_mast", "readout_housing"))
    cube_mod = library.scene_module("dry_cube")

    hall, hall_body = hall_and_roof(s)
    hall = hall + hall_ribs(s)
    annex, annex_body = capped(s, "switch_vault")
    dome = containment(s)
    shaft, band = stack(s)
    intake_block, intake_mouths = intake(s)
    outfall_block, outfall_mouth = outfall(s)
    hatch = hatch_parts(s)
    bay = breaker_hatch(s)
    plinth = cube_plinth(s)
    pole, head, face = work_light(s)
    conduit = link_conduit(s, next(c for c in s.p["cables"] if c["id"] == "cube_link"))

    # ---- checks ----
    hx0, hx1, hy0, hy1, hz0, hz1 = box_of(s, "hall")
    expect_grounded(hall_body, "hall, half-sunk (its base is the program's)", ground_y=hy0)
    lo, hi = bbox_mm(hall_body)
    expect(abs(lo[0] - hx0) <= 1 and abs(hi[0] - hx1) <= 1 and abs(lo[2] - hz0) <= 1 and abs(hi[2] - hz1) <= 1,
           "the hall body is the program's footprint")
    expect(abs(bbox_mm(hall)[1][1] - hy1) <= 1, "the hall's roof is the program's height")
    rx0, rx1, ry0, ry1, rz0, rz1 = box_of(s, "roof")
    expect(abs(ry1 - hy1) <= 1 and rx0 < hx0 and rx1 > hx1 and rz0 < hz0 and rz1 > hz1,
           "the roof slab tops the hall and overhangs every wall")
    rlo, rhi = bbox_mm(hall)
    expect(abs(rlo[0] - rx0) <= 1 and abs(rhi[0] - rx1) <= 1 and abs(rlo[2] - rz0) <= 1 and abs(rhi[2] - rz1) <= 1,
           "the overhang is the program's roof")
    expect_grounded(annex_body, "switchyard annex, half-sunk", ground_y=box_of(s, "switch_vault")[2])
    expect(dome.distance_to(hall) <= 1.0, "the containment drum stands on the hall's roof")
    expect(shaft.distance_to(hall) <= 1.0, "the vent stack stands on the hall's roof")
    ce_ = s.els["containment"]
    dlo, dhi = bbox_mm(dome)
    expect(dhi[1] <= ce_.top * M + DOME_RISE + 1.0, "the dome rises no more than its rise")
    expect(dlo[1] >= ce_.base * M - 51.0, "the containment goes no lower than the hall's roof")
    expect(dlo[0] >= (ce_.at[0] - ce_.r) * M - 1.0 and dhi[0] <= (ce_.at[0] + ce_.r) * M + 1.0
           and dlo[2] >= (ce_.at[1] - ce_.r) * M - 1.0 and dhi[2] <= (ce_.at[1] + ce_.r) * M + 1.0,
           "the dome stays within its drum's footprint")
    expect_grounded(intake_block, "cooling-water intake")
    expect_grounded(outfall_block, "outfall")
    expect(intake_block.distance_to(hall_body) <= 1.0 and outfall_block.distance_to(hall_body) <= 1.0,
           "the intake and the outfall meet the hall")
    expect_grounded(plinth, "cube plinth")
    expect_grounded(union([pole, head]), "cube work light", ground_y=box_of(s, "cube_plinth")[3])
    mast, strobe = s.els["marker_mast"], s.els["strobe"]
    mproxy = column(8, mast.r * M, mast.base * M, strobe.top * M, mast.at[0] * M, mast.at[1] * M)
    expect_grounded(mproxy, "marker mast, on the hall's roof", ground_y=ry1)
    expect(rx0 < mast.at[0] * M < rx1 and rz0 < mast.at[1] * M < rz1, "the marker mast stands within the roof")
    expect(abs(strobe.base - mast.top) <= 1e-6 and strobe.at == mast.at, "the strobe tops the marker mast")
    tall = strobe.top - mast.base
    mast_heights = library.scene_module("marker_mast").HEIGHTS
    mast_variant = next((n for n, h in mast_heights.items() if abs(h / M - tall) <= 0.01), None)
    expect(mast_variant is not None, f"the marker mast is {tall:.2f} m from roof to strobe top; marker_mast comes in "
           + ", ".join(f"{n} {h / M:g} m" for n, h in mast_heights.items()))
    expect(strobe.base * M >= ry1 + STROBE_CLEAR, f"the strobe's base is {strobe.base * M - ry1:.0f} mm above the roof; "
           f"it must clear it by {STROBE_CLEAR:.0f} mm")
    glands = sorted((e for e in s.els.values() if e.id.startswith("gland_")), key=lambda e: e.id)
    expect(len(glands) == 2, f"{len(glands)} glands; the plant has 2")
    vault_bounds = s.els["switch_vault"].bounds()
    for e in glands:
        want = gland["sizes"]["hub"]["radius_mm"]
        expect(abs(e.r * M - want) <= 1, f"{e.id}'s radius {e.r} m is not the cable_gland_hub's brim, {want / M:.3f} m")
        expect(abs(e.at[1] - vault_bounds[3]) <= 1e-6 and vault_bounds[0] < e.at[0] < vault_bounds[1],
               f"{e.id} is on the annex's back wall")
        expect(wall_heading_deg(e.at[0], e.at[1], vault_bounds) == 0.0, f"{e.id} faces out of the back (+z)")

    # service points: the working height band, fits the hall wall, clear water in front
    lo_m, hi_m = (v * M for v in s.c["service_height_m"])
    obstacles = {"hall": hall, "cube_plinth": plinth, "cube_chamber": prog_box(s, "cube_chamber"), "cube_lock": prog_box(s, "cube_lock"),
                 "cube_link": conduit, "mast": mproxy, "intake": intake_block, "outfall": outfall_block}
    for sp in s.p["service_points"]:
        if sp["element"] != "hall":
            continue
        above = (sp["y"] - sp["stand_y"]) * M
        expect(lo_m <= above <= hi_m, f"{sp['id']}: centre is {above:.0f} mm above the diver's footing; a diver works {lo_m:.0f}-{hi_m:.0f}")
        w, h = (sp["size"][0] * M, sp["size"][1] * M) if "size" in sp else (BAY_W, BAY_H) if sp["id"] == "breaker_bay" else (HATCH_W, HATCH_H)
        cy = hatch["y"] if sp["id"] == "plant_hatch" else sp["y"] * M
        expect(0.0 <= cy - h / 2 and cy + h / 2 <= hy1 - CAP_T, f"{sp['id']}: fits within the hall wall above the seabed")
        cx, cz = sp["at"][0] * M, sp["at"][1] * M
        vol = bx(cx - w / 2, cx + w / 2, cy - h / 2, cy + h / 2, cz - FRONT_DEPTH, cz - READOUT_DEPTH - 20.0)
        found = _hits({k: v for k, v in obstacles.items() if k != "hall"}, vol)
        expect(not found, f"{sp['id']}: {FRONT_DEPTH / M:g} m of clear water in front is blocked by {', '.join(found)}")
        expect(not _hits({"hall": hall}, bx(cx - w / 2, cx + w / 2, cy - h / 2, cy + h / 2, cz - FRONT_DEPTH, cz - RIB_T - 20.0)),
               f"{sp['id']}: a hall rib stands in front of its opening")

    # the gap between the hall and the cube is clear for a diver, beside the link
    gap_z0, gap_z1 = box_of(s, "cube_plinth")[5], hz0 - RIB_T
    expect(gap_z1 - gap_z0 >= 2500.0, f"the gap between hall front and cube plinth is {gap_z1 - gap_z0:.0f} mm; a diver needs 2.5 m")
    for cx in (0.0, -1400.0):
        col = bx(cx - DIVER_W / 2, cx + DIVER_W / 2, 300.0, DIVER_H, gap_z0 + 20.0, gap_z1)
        blocked = _hits({k: v for k, v in obstacles.items() if k != "hall"}, col)
        expect(not blocked, f"the gap between hall and cube is blocked at x={cx:.0f} by {', '.join(blocked)}")

    expect(conduit.distance_to(hall_body) <= 25.0, "cube_link meets the hall")
    expect(conduit.distance_to(prog_box(s, "cube_chamber")) <= 25.0, "cube_link meets the cube's chamber")
    expect_grounded(conduit, "cube_link conduit")

    # the cube instance: its footprint and saddle land on the program's
    ce, saddle = s.els["cube_chamber"], s.els["cube_dock_saddle"]
    cx, cz = ce.centre()
    cube_y = ce.base
    docked = cube_mod.anchors_m()["dock_saddle"]
    want = next(i["at"] for i in s.p["include"] if i["id"] == "cube")
    expect(abs(cx - want[0]) <= 0.01 and abs(cz - want[1]) <= 0.01, f"the cube stands at ({cx:.2f}, {cz:.2f}) m, not the program's include {want}")
    expect(abs(cube_y + docked[1] - saddle.top) <= 0.1, f"the cube instance's saddle top is {cube_y + docked[1]:.2f} m; the program's is {saddle.top:.2f}")
    lock = cube_mod.anchors_m()["diver_lock"]
    sp_lock = next(p for p in s.p["service_points"] if p["id"] == "cube_diver_lock")
    expect(math.hypot(cx + lock[0] - sp_lock["at"][0], cz + lock[2] - sp_lock["at"][1]) <= 0.1, "the cube's lock door is at the program's cube_diver_lock")

    # the docked sub: keel on the saddle, nothing in its envelope, the approach clear
    sx, sz = s.p["sub_hover"]["at"]
    heading = s.p["sub_hover"].get("heading", "x")
    sub = s.p["site"]["sub"]
    keel = s.keel_y
    expect(abs(keel - saddle.top) <= 1e-6, "the docked keel is not the saddle's top")
    top = (keel + sub["height_m"]) * M
    under = {k: v for k, v in obstacles.items() if k != "cube_chamber"}
    under.update({"dome": dome, "stack": shaft, "annex": annex})
    expect_dock_envelope((sx * M, top, sz * M), under, "the cube's saddle", heading=heading)
    ap = s.p["approach"]
    expect_clear_approach((ap["from"][0] * M, top, ap["from"][1] * M), (sx * M, top, sz * M), under, what="power plant", heading=heading)

    # the baked building stands where the massing does: its bounds are the massing's, within HALL_FIT
    built = read_glb(HALL_GLB)
    mass = bd.Compound([hall, annex, dome, shaft, intake_block, outfall_block])
    mlo, mhi = bbox_mm(mass)
    blo, bhi = ([v * M for v in b] for b in built["bounds"])
    for ax, name in enumerate("xyz"):
        expect(abs(blo[ax] - mlo[ax]) <= HALL_FIT and abs(bhi[ax] - mhi[ax]) <= HALL_FIT,
               f"the baked building spans {blo[ax]:.0f}..{bhi[ax]:.0f} mm in {name}; its massing spans {mlo[ax]:.0f}..{mhi[ax]:.0f}: "
               "rebuild it from the program (tools/kiln_spike/power_plant.kiln.js)")
    hall_tris = sum(built["surfaces"].values())

    # ---- files ----
    site_solids = [Solid(conduit, "trim_black"),
                   Solid(pole, "concrete_dark"), Solid(head, "infra_metal"), Solid(face, "lamp_work")]
    site_glb = export_solids_glb(site_solids, d / f"{SLUG}_site.glb", "PowerPlantSite")
    # The stack's lamp band is its own mesh, so the dive can darken it when the plant has no power (JunctionLamp).
    lamp = export_solids_glb([Solid(band, "infra_lamp_amber")], d / f"{SLUG}_lamp.glb", "PowerPlantLamp")
    parts = len(glands) * gland["triangles"] + mast_e["triangles"] + readout["triangles"]
    triangles = hall_tris + site_glb["triangles"] + lamp["triangles"] + parts

    sc = Scene("PowerPlant", script=None)
    sc.node("Exterior")
    sc.node("Building", parent="Exterior", instance=HALL_SCENE)
    sc.node("Site", parent="Exterior", instance=site_glb["glb"])
    triangles += access_cube.plinth(sc, prog_box(s, "cube_plinth"), cx, cz)
    expect(triangles <= BUDGET, f"{triangles} triangles including the parts; the facilities budget is {BUDGET} (the cube is its own scene)")
    sc.node("Lamp", instance=lamp["glb"])
    sc.node("DryCube", instance=scene_path("dry_cube"), props={"transform": Xform(origin=(cx, cube_y, cz))})
    for e in glands:
        sc.node("Gland_" + e.id.removeprefix("gland_"), instance=gland["sizes"]["hub"]["scene"],
                props={"transform": Xform(rot_y(wall_heading_deg(e.at[0], e.at[1], vault_bounds)), (e.at[0], 0.0, e.at[1]))})
    mx, mz = mast.at
    sc.node("MarkerMast", instance=mast_e["variants"][mast_variant], props={"transform": Xform(origin=(mx, mast.base, mz))})
    rp = next(p for p in s.p["service_points"] if p["id"] == "readout")
    sc.node("Readout", instance=readout["scene"],
            props={"transform": Xform(rot_y(180.0), (rp["at"][0], rp["y"], rp["at"][1] - READOUT_DEPTH / M))})
    anchors = {p["id"]: (p["at"][0], p["y"], p["at"][1]) for p in s.p["service_points"] if p["element"] == "hall"}
    anchors["plant_hatch"] = (anchors["plant_hatch"][0], hatch["y"] / M, anchors["plant_hatch"][2])
    anchors["sub_hover"] = (sx, keel, sz)
    anchors["sub_dock"] = (saddle.centre()[0], saddle.top, saddle.centre()[1])
    anchors["hall"] = ((hx0 + hx1) / 2 / M, hy1 / M, (hz0 + hz1) / 2 / M)
    ax0, ax1, _, ay1, az0, az1 = box_of(s, "switch_vault")
    anchors["vault"] = ((ax0 + ax1) / 2 / M, ay1 / M, (az0 + az1) / 2 / M)     # where the network hums, as a junction's vault
    anchors["beacon"] = (mx, s.els["strobe"].top, mz)
    for name, pos in anchors.items():
        sc.node(name, type_="Marker3D", props={"transform": Xform(origin=pos)})
    # One box per massing element, so the sub can hover over the plinth and past the stack: the plant is too large and
    # too uneven for the single bounding box a junction's vault gets (JunctionVault uses this body where present).
    sc.node("Collision", type_="StaticBody3D")
    for name, shape in colliders(hall_body, prog_box(s, "roof"), annex, dome, shaft, intake_block, outfall_block, plinth):
        bb = shape.bounding_box()
        size = (bb.size.X / M, bb.size.Y / M, bb.size.Z / M)
        centre = (bb.center().X / M, bb.center().Y / M, bb.center().Z / M)
        sh = sc.sub("BoxShape3D", name.lower(), {"size": size})
        sc.node(name, parent="Collision", type_="CollisionShape3D", props={"transform": Xform(origin=centre), "shape": sh})
    sc.write(d / f"{SLUG}.tscn")

    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cameras(s), indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
    write_entry(GROUP, SLUG, {
        "kind": "facility",
        "summary": "Power plant site: a baked concrete reactor hall (pilastered, corbelled roof, kiln-modelled after concept v6) half-sunk in the seabed with a containment drum and dome "
                   "and a vent stack on its roof, a cooling-water intake and an outfall on its sides, a switchyard annex at the back "
                   "with two hub cable_gland instances, a personnel hatch and a readout_housing on its front, a marker mast with its "
                   "strobe, the cube_link conduit and the shared dry_cube on its plinth in front, where the sub docks on the roof "
                   "saddle. The stack's lamp band is its own Lamp node (the dive darkens it without power), and a Collision body "
                   "holds a box per massing element. Static; anchors only.",
        "tags": ["facility", "power plant", "reactor", "network", "unmanned", "site", "hatch", "readout", "dry cube", "lamp", "collision"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": None},
        "anchors": sorted(anchors),
        "footprint_mm": [round((s.pad[1] - s.pad[0]) * M), round((s.pad[3] - s.pad[2]) * M)],
        "mount": "the program's site frame: seabed at Y=0, front toward -z, cables out toward +z; the hall is half-sunk (base at -1.5 m)",
        "uses": USES,
        "triangles": triangles,
    })
    return {"slug": SLUG, "triangles": triangles}
