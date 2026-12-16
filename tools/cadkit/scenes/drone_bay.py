"""drone_bay: the unmanned drone bay site (concept #1052, draft #927; program `assets/models/facilities/drone_bay/program.yaml`).

A ribbed concrete hangar on a plinth, open at the front (toward -Z), with side walls, external ribs, a deep roof slab
carried by the side walls, a charging spine along the back wall, three cradles (the west one holds the racked survey
drone), a beacon mast, a homing pinger and two work lights. No cable is built (#2465): `cube_link` is a pair of glands (one
on the hangar's back wall, the cube's `Gland_south`) and `power_in` a lead from the cube's `Gland_north` off the site;
the game lays both (`cadkit.site_cables`, `src/network/site_cables.gd`). The shared dry maintenance cube
(`dry_cube`) is instanced at the program's `cube_chamber`/`cube_lock` (the included access cube); a lost drone lies on the seabed off the pad.
The hangar itself (plinth, walls, fins, back wall, spine plinth, roof and soffit beams) is the baked model
`hangar/drone_bay_hangar.tscn` (#2426): a kiln program built and baked by `tools/structure_kit/structure.py`
(`drone_bay_hangar` in its manifest). Its solids here are the massing the checks measure; the baked hangar must stay
within `HANGAR_FIT` of them. `Exterior` holds it as `Building`, beside `CubePlinth` (the access cube's baked plinth,
`cadkit.access_cube`, #2452) and `Site` (mast, pinger, work lights). The interior (hangar inside) and the lost drone are separate GLBs. No script; the Marker3D anchors are named for
the program. Frame: the program's site frame (metres in the scene, millimetres in CAD): y up from the seabed (0), the
front toward -Z. The layout is `cadkit.site.load(program.yaml)`: every element is read from it, none is retyped here.
"""
import json
import math

import build123d as bd

from cadkit import access_cube, library, site as cadsite, site_cables
from cadkit.facility_checks import (_envelope, _hits, _march, expect_clear_approach, expect_grounded, expect_interior_inside, expect_opening,
                                    expect_overhang_supported)
from cadkit.library import note, out_dir, res, scene_path, write_entry
from cadkit.solids import Solid, bbox_mm, expect, export_solids_glb, read_glb
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "drone_bay", "facilities"
USES: list[str] = ["dry_cube", "cable_gland"]

PROGRAM = library.REPO / "assets" / "models" / "facilities" / SLUG / "program.yaml"
HANGAR_SCENE = "res://assets/models/facilities/drone_bay/hangar/drone_bay_hangar.tscn"
HANGAR_GLB = library.REPO / "assets" / "models" / "facilities" / SLUG / "hangar" / "drone_bay_hangar.glb"
HANGAR_FIT = 250.0                          # how far (mm) the baked hangar's bounds may differ from its massing's
M = 1000.0                                  # the program is in metres, CAD in millimetres

RIB_BACK_T = 600.0                          # header wall over the spine, to the roof
BEAM_D, BEAM_W = 300.0, 400.0               # soffit beams under the roof slab
CRADLE_RAIL_W, CRADLE_RAIL_H = 200.0, 500.0


def bx(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float) -> bd.Shape:
    b = bd.Box(x1 - x0, y1 - y0, z1 - z0, align=(bd.Align.MIN, bd.Align.MIN, bd.Align.MIN))
    return b.moved(bd.Location((x0, y0, z0)))


def cyl(cx: float, cz: float, r: float, y0: float, y1: float) -> bd.Shape:
    c = bd.Cylinder(r, y1 - y0, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN))     # along +Z from 0
    c = c.rotate(bd.Axis.X, -90)                                                              # now along +Y, from 0
    return c.moved(bd.Location((cx, y0, cz)))


def union(parts: list[bd.Shape]) -> bd.Shape:
    out = parts[0]
    for p in parts[1:]:
        out = out + p
    return out


def element_box(e) -> tuple[float, float, float, float, float, float]:
    """(x0, x1, y0, y1, z0, z1) mm of a program element."""
    x0, x1, z0, z1 = e.bounds()
    return x0 * M, x1 * M, e.base * M, e.top * M, z0 * M, z1 * M


def prog_box(s, id_: str) -> bd.Shape:
    return bx(*element_box(s.els[id_]))


def prog_shape(s, id_: str) -> bd.Shape:
    e = s.els[id_]
    if e.kind == "box":
        return prog_box(s, id_)
    return cyl(e.at[0] * M, e.at[1] * M, e.r * M, e.base * M, e.top * M)


def drone(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, nose_z: int) -> list[Solid]:
    """A plain survey-drone placeholder: a body, a nose block toward +/-Z (nose_z), a stripe and a beacon lamp."""
    h = y1 - y0
    body = bx(x0, x1, y0, y1 - 0.25 * h, z0, z1)
    deck = bx(x0 + 0.1 * (x1 - x0), x1 - 0.1 * (x1 - x0), y1 - 0.25 * h, y1, z0 + 0.25 * (z1 - z0), z1 - 0.25 * (z1 - z0))
    nz0, nz1 = (z1 - 0.18 * (z1 - z0), z1) if nose_z > 0 else (z0, z0 + 0.18 * (z1 - z0))
    nose = bx(x0 + 20, x1 - 20, y0 + 0.1 * h, y1 - 0.3 * h, nz0, nz1)
    stripe = bx(x0 - 15, x1 + 15, y0 + 0.35 * h, y0 + 0.5 * h, z0 + 0.45 * (z1 - z0), z0 + 0.55 * (z1 - z0))
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    lamp = cyl(cx, cz, 60.0, y1, y1 + 120.0)
    return [Solid(body, "infra_metal_light"), Solid(deck, "infra_metal"), Solid(nose, "infra_metal"), Solid(stripe, "infra_lamp_yellow"),
            Solid(lamp, "infra_lamp_red")]


def exterior(s) -> tuple[list[Solid], dict[str, bd.Shape], bd.Shape]:
    """The hangar's outside. Returns the site's own solids (the hangar itself is the baked model), the named obstacle
    shapes for the approach checks, and the hangar's massing, which the baked model must match."""
    plinth = prog_box(s, "plinth")
    walls = {"wall_w": prog_box(s, "wall_w"), "wall_e": prog_box(s, "wall_e")}
    ribs = [prog_box(s, i) for i in s.els if i.startswith("rib_")]
    roof = prog_box(s, "roof")
    spine = prog_box(s, "spine")
    rx0, rx1, ry0, ry1, rz0, rz1 = element_box(s.els["roof"])
    sx0, sx1, sy0, sy1, sz0, sz1 = element_box(s.els["spine"])
    header = bx(sx0, sx1, sy1, ry0, sz1 - RIB_BACK_T, sz1)                       # closes the back wall up to the roof
    # soffit beams under the slab, a coffered ceiling: cross beams along X and long beams along Z, none on the centre line
    wall_x0, wall_x1 = element_box(s.els["wall_w"])[1], element_box(s.els["wall_e"])[0]
    beams = [bx(wall_x0, wall_x1, ry0 - BEAM_D, ry0, z - BEAM_W / 2, z + BEAM_W / 2) for z in (-1000.0, 2500.0)]
    beams += [bx(x - BEAM_W / 2, x + BEAM_W / 2, ry0 - BEAM_D, ry0, rz0, sz0) for x in (-5200.0, -2600.0, 2600.0, 5200.0)]
    beams = [b for b in beams]
    mast = prog_shape(s, "mast")
    beacon = prog_shape(s, "beacon")
    pinger = prog_shape(s, "pinger")
    pe = s.els["pinger"]
    band = cyl(pe.at[0] * M, pe.at[1] * M, pe.r * M + 20.0, (pe.base + 0.45) * M, (pe.base + 0.55) * M)
    lights, heads = [], []
    for i in ("work_light_w", "work_light_e"):
        e = s.els[i]
        x, z, top = e.at[0] * M, e.at[1] * M, e.top * M
        lights.append(cyl(x, z, e.r * M, 0.0, top - 300.0))
        heads.append(bx(x - 300.0, x + 300.0, top - 300.0, top, z - 250.0, z + 250.0))
    cube_plinth = prog_box(s, "cube_plinth")

    # ---- checks ----
    expect_grounded(plinth, "plinth")
    expect_grounded(cube_plinth, "cube plinth")
    base = element_box(s.els["wall_w"])[2]
    for name, w in walls.items():
        expect_grounded(w, name, ground_y=base)
    for i in [i for i in s.els if i.startswith("rib_")]:
        expect_grounded(prog_box(s, i), i, ground_y=base)
    expect_grounded(spine, "spine", ground_y=base)
    expect_grounded(union(heads + lights), "work lights")
    expect_grounded(union(lights), "work light poles")
    expect_grounded(mast, "mast", ground_y=ry1)
    expect_grounded(pinger, "pinger", ground_y=ry1)
    expect_overhang_supported(roof, "roof slab over the open front", walls, ground_y=base)
    # the roof really is on both walls, one each side
    for name, w in walls.items():
        wlo, whi = bbox_mm(w)
        expect(rx0 < wlo[0] and whi[0] < rx1, f"roof slab does not span {name}")
    exterior_shape = union([plinth, *walls.values(), *ribs, roof, spine, header, *beams, mast, beacon, pinger, band, *lights, *heads])
    # the open front: clear for the drones to launch (a 3 m survey drone: 6 m wide, 3.5 m high), measured in the built shape
    fz = element_box(s.els["roof"])[4] + 300.0
    floor = element_box(s.els["plinth"])[3]
    w, h = expect_opening(exterior_shape, "open front", (0.0, floor + 1500.0, fz), "x", 6000.0, 3500.0, sill_y=floor)
    hangar = union([plinth, *walls.values(), *ribs, roof, spine, header, *beams])
    solids = [Solid(mast, "infra_metal"), Solid(pinger, "infra_metal_light"), Solid(band, "infra_lamp_yellow"),
              Solid(beacon, "infra_lamp_red"), Solid(union(lights), "infra_metal"), Solid(union(heads), "lamp_work")]
    obstacles = {"plinth": plinth, "wall_w": walls["wall_w"], "wall_e": walls["wall_e"], "roof": roof, "spine": spine,
                 **{f"rib {i}": r for i, r in enumerate(ribs)}, "work_light_w": union([lights[0], heads[0]]),
                 "work_light_e": union([lights[1], heads[1]]), "mast": mast}
    return solids, obstacles, hangar


def interior(s) -> tuple[list[Solid], dict[str, bd.Shape]]:
    """The hangar inside: three cradles, the charging spine's fittings, the racked drone. Returns the solids and the hatch."""
    floor = element_box(s.els["plinth"])[3]
    sx0, sx1, sy0, sy1, sz0, sz1 = element_box(s.els["spine"])
    solids: list[Solid] = []
    rails, ties, saddles = [], [], []
    for c in ("cradle_w", "cradle_c", "cradle_e"):
        x0, x1, y0, y1, z0, z1 = element_box(s.els[c])
        y0 -= 20.0                                                 # a hair into the plinth, so the base never floats
        r = [bx(x0, x0 + CRADLE_RAIL_W, y0, y1, z0, z1), bx(x1 - CRADLE_RAIL_W, x1, y0, y1, z0, z1)]
        rails += r
        zs = [z0 + 400.0 + k * 1500.0 for k in range(int((z1 - z0 - 800.0) // 1500.0) + 1)]
        ties += [bx(x0 + CRADLE_RAIL_W, x1 - CRADLE_RAIL_W, y0, y0 + 150.0, z - 100.0, z + 100.0) for z in zs]
        expect_grounded(union(r + ties[-len(zs):]), c, ground_y=floor)
        # charger on the spine's face for this cradle, with its drop to the rail
        cx = (x0 + x1) / 2
        charger = bx(cx - 450.0, cx + 450.0, floor + 1000.0, floor + 1900.0, sz0 - 150.0, sz0)
        plate = bx(cx - 300.0, cx + 300.0, floor + 450.0, floor + 950.0, sz0 - 60.0, sz0)
        saddles += [charger, plate]
        solids.append(Solid(bx(cx - 160.0, cx + 160.0, floor + 1250.0, floor + 1450.0, sz0 - 190.0, sz0 - 150.0), "indicator_ok"))
    solids += [Solid(union(rails), "infra_metal_light"), Solid(union(ties), "infra_metal"), Solid(union(saddles), "infra_metal")]
    # the neon strip along the spine, and a cable tray under it
    solids.append(Solid(bx(sx0 + 300.0, sx1 - 300.0, sy1 - 450.0, sy1 - 350.0, sz0 - 40.0, sz0), "infra_lamp_amber"))
    solids.append(Solid(bx(sx0 + 300.0, sx1 - 300.0, floor + 2300.0, floor + 2500.0, sz0 - 80.0, sz0), "trim_black"))
    # the racked drone, in the west cradle, on two saddles
    dx0, dx1, dy0, dy1, dz0, dz1 = element_box(s.els["drone_home"])
    cradle_saddles = [bx(dx0, dx1, floor, dy0, z - 200.0, z + 200.0) for z in (dz0 + 500.0, dz1 - 500.0)]
    solids.append(Solid(union(cradle_saddles), "infra_metal"))
    solids += drone(dx0, dx1, dy0, dy1, dz0, dz1, nose_z=-1)
    # its battery hatch, on the east face toward the aisle: the service point
    sp = next(p for p in s.p["service_points"] if p["id"] == "drone_battery")
    hx, hz, hy = sp["at"][0] * M, sp["at"][1] * M, sp["y"] * M
    hatch = bx(hx, hx + 30.0, hy - 150.0, hy + 150.0, hz - 200.0, hz + 200.0)
    solids.append(Solid(hatch, "infra_metal"))
    # the hatch: its centre in the service band, with clear water in front (+X, faces east), measured on what was built
    lo, hi = s.c.get("service_height_m", [0.6, 1.8])
    hlo, hhi = bbox_mm(hatch)
    centre_y = (hlo[1] + hhi[1]) / 2
    height_above = (centre_y - sp["stand_y"] * M) / M
    expect(lo <= height_above <= hi, f"drone_battery hatch centre is {height_above:.2f} m above where the diver hangs; the band is {lo}-{hi}")
    others = union([sol.shape for sol in solids if sol.shape is not hatch and sol.shape is not None] + list(cradle_saddles))
    clear = _march(others, (hhi[0] + 10.0, centre_y, hz), 0, 1, 4000.0)
    need = s.c.get("service_room_m", 1.5) * M
    expect(clear >= need, f"drone_battery hatch has {clear:.0f} mm of clear water in front; the program needs {need:.0f}")
    return solids, {"hatch": hatch}


def lost_drone(s) -> list[Solid]:
    x0, x1, y0, y1, z0, z1 = element_box(s.els["lost_drone"])
    d = drone(x0, x1, y0, y1, z0, z1, nose_z=1)
    expect_grounded(union([x.shape for x in d[:3]]), "lost drone", ground_y=0.0)
    return d


def anchors_m(s, keel_y: float) -> dict[str, tuple[float, float, float]]:
    def mid(i: str) -> tuple[float, float, float]:
        e = s.els[i]
        cx, cz = e.centre()
        return (cx, e.base + e.height / 2, cz)

    sp = {p["id"].removeprefix("cube_"): p for p in s.p["service_points"]}
    return {
        "cradle_w": mid("cradle_w"), "cradle_c": mid("cradle_c"), "cradle_e": mid("cradle_e"),
        "drone_battery": (sp["drone_battery"]["at"][0], sp["drone_battery"]["y"], sp["drone_battery"]["at"][1]),
        "lost_drone": mid("lost_drone"),
        "chamber": mid("cube_chamber"),
        "diver_lock": (sp["diver_lock"]["at"][0], sp["diver_lock"]["y"], sp["diver_lock"]["at"][1]),
        "sub_hover": (s.p["sub_hover"]["at"][0], keel_y, s.p["sub_hover"]["at"][1]),
        "sub_dock": (*s.els["cube_dock_saddle"].centre()[:1], s.els["cube_dock_saddle"].top, s.els["cube_dock_saddle"].centre()[1]),
        "beacon": mid("beacon"),
    }


def cameras(s) -> list[dict]:
    """The program's cameras, in the sea light. Godot's field of view is vertical; the program's lens is a 36 mm-wide frame at 16:9."""
    out = []
    for c in s.p["cameras"]:
        hf = math.atan(18.0 / c["lens"])
        fov = math.degrees(2 * math.atan(math.tan(hf) * 9.0 / 16.0))
        out.append({"name": c["id"], "pos": c["pos"], "look_at": c["look"], "fov": round(fov, 1), "light": "sea",
                    "reach": 100 if c["id"] in ("approach", "three_quarter", "lost_drone", "overview") else 60})
    return out


def build() -> dict:
    s = cadsite.load(PROGRAM)
    failed, _ = cadsite.check(s)
    expect(not failed, "the site program no longer checks clean: " + "; ".join(failed))
    d = out_dir(GROUP, SLUG)
    ext_solids, obstacles, hangar = exterior(s)
    int_solids, _ = interior(s)
    lost = lost_drone(s)
    ext_shape = union([hangar] + [x.shape for x in ext_solids])
    int_shape = union([x.shape for x in int_solids])
    expect_interior_inside(int_shape, ext_shape, "hangar interior")
    keel_y = s.keel_y
    expect(keel_y >= s.c.get("hover_clear_m", 2.0) * M / M - 1e-9, f"the sub's keel is {keel_y:.1f} m up; the program needs {s.c.get('hover_clear_m', 2.0)} m")

    # the cube instance (placed below at the chamber's floor centre) matches the program's cube_chamber, cube_lock and cube_dock_saddle
    ce = s.els["cube_chamber"]
    cx, cz = ce.centre()
    cube_y = element_box(s.els["cube_chamber"])[2]
    cube_local = library.scene_module("dry_cube").anchors_m()
    lock_e, saddle_e = s.els["cube_lock"], s.els["cube_dock_saddle"]
    lock_mid = ((lock_e.bounds()[0] + lock_e.bounds()[1]) / 2, (lock_e.bounds()[2] + lock_e.bounds()[3]) / 2)
    sx_, sz_ = saddle_e.centre()
    expect(abs(cx - sx_) <= 0.1 and abs(cz - sz_) <= 0.1, f"the program's saddle is centred at ({sx_:.2f}, {sz_:.2f}) m, not on the cube at ({cx:.2f}, {cz:.2f})")
    expect(abs(lock_mid[1] - cz) <= 0.1 and abs(lock_e.bounds()[0] - ce.bounds()[1]) <= 0.1,
           "the program's cube_lock does not abut the cube_chamber on its +X face")
    docked = cube_local["dock_saddle"]
    expect(abs(cube_y / M + docked[1] - saddle_e.top) <= 0.1,
           f"the cube instance's saddle top is at {cube_y / M + docked[1]:.2f} m; the program's cube_dock_saddle tops at {saddle_e.top:.2f} m")
    expect(abs(cx + docked[0] - sx_) <= 0.1 and abs(cz + docked[2] - sz_) <= 0.1, "the cube instance's saddle is not at the program's cube_dock_saddle")
    cube_lock = cube_local["diver_lock"]                                                # metres, in the cube's own frame
    lx, lz = cx + cube_lock[0], cz + cube_lock[2]
    sp_lock = next(p for p in s.p["service_points"] if p["id"] == "cube_diver_lock")
    expect(math.hypot(lx - sp_lock["at"][0], lz - sp_lock["at"][1]) <= 0.1,
           f"the cube's lock door lands at ({lx:.2f}, {lz:.2f}) m; the program's diver_lock is at {sp_lock['at']}")
    expect(abs(element_box(ce)[0] - (cx * M - 2000.0)) <= 100.0 and abs(element_box(lock_e)[1] - (cx * M + 3500.0)) <= 100.0,
           "the cube instance's footprint (4 m chamber + 1.5 m lock) does not match the program's cube_chamber and cube_lock")

    # the cube is the one thing that may stand under the docked hull: the sub rests on its saddle
    cube_solid = union([prog_box(s, "cube_chamber"), prog_box(s, "cube_lock"), prog_box(s, "cube_dock_saddle")])
    hx, hz = s.p["sub_hover"]["at"]
    heading = s.p["sub_hover"].get("heading", "x")
    sub = s.p["site"]["sub"]
    top = (keel_y + sub["height_m"]) * M
    everything = {**obstacles, "lost_drone": union([x.shape for x in lost])}
    expect(s.p["sub_hover"].get("dock", {}).get("from") == "below", "the program's sub no longer docks from below onto the cube")
    expect(abs(keel_y - s.els["cube_dock_saddle"].top) <= 1e-6, "the docked keel is not the saddle's top")
    hull_env = _envelope((hx * M, top, hz * M), heading, 0.0, 0.0)
    hit = _hits({**everything, "cube_plinth": prog_box(s, "cube_plinth")}, hull_env)
    expect(not hit, f"{', '.join(hit)} rise into the docked sub's hull")
    # the approach from the program's start to the docked position: the hull sweeps clear of the bay and the cube
    ap = s.p["approach"]
    expect_clear_approach((ap["from"][0] * M, top, ap["from"][1] * M), (ap["to"][0] * M, top, ap["to"][1] * M),
                          {**everything, "cube": cube_solid, "cube_plinth": prog_box(s, "cube_plinth")}, what="drone bay", heading=heading)
    anchors = anchors_m(s, keel_y)
    # the baked hangar stands where its massing does, within HANGAR_FIT (it goes below the seabed; the massing stops at it)
    built = read_glb(HANGAR_GLB)
    blo, bhi = ([v * M for v in b] for b in built["bounds"])
    mlo, mhi = bbox_mm(hangar)
    for ax, name in enumerate("xyz"):
        lo_ok = blo[ax] <= mlo[ax] + HANGAR_FIT if ax == 1 else abs(blo[ax] - mlo[ax]) <= HANGAR_FIT
        expect(lo_ok and abs(bhi[ax] - mhi[ax]) <= HANGAR_FIT,
               f"the baked hangar spans {blo[ax]:.0f}..{bhi[ax]:.0f} mm in {name}; its massing spans {mlo[ax]:.0f}..{mhi[ax]:.0f}: "
               "rebuild it (structure.py build drone_bay_hangar)")
    ext = export_solids_glb(ext_solids, d / f"{SLUG}_site.glb", "DroneBaySite")
    inn = export_solids_glb(int_solids, d / f"{SLUG}_interior.glb", "DroneBayInterior")
    lst = export_solids_glb(lost, d / f"{SLUG}_lost_drone.glb", "DroneBayLostDrone")
    gland = library.entry("cable_gland")["sizes"]["field"]
    triangles = sum(built["surfaces"].values()) + ext["triangles"] + inn["triangles"] + lst["triangles"] + gland["triangles"]

    sc = Scene("DroneBay")
    sc.node("Exterior")
    sc.node("Building", parent="Exterior", instance=HANGAR_SCENE)
    sc.node("Site", parent="Exterior", instance=ext["glb"])
    triangles += access_cube.plinth(sc, prog_box(s, "cube_plinth"), cx, cz)
    expect(triangles <= 60000, f"{triangles} triangles; the facilities budget is 60000")
    sc.node("Interior", instance=inn["glb"])
    sc.node("LostDrone", instance=lst["glb"], props={"metadata/offpad": True})
    floor = cube_y / M
    sc.node("DryCube", instance=scene_path("dry_cube"), props={"transform": Xform(origin=(cx, floor, cz))})
    # The cables are laid by the game between glands (src/network/site_cables.gd): cube_link from the hangar's back wall
    # to the cube's south gland, power_in from the cube's north gland off the site. Both cross the plinths on top.
    back_z = element_box(s.els["spine"])[5] / M
    hangar_floor = element_box(s.els["plinth"])[3] / M
    sc.node("Gland_cube_link", instance=gland["scene"], props={"transform": Xform(origin=(cx, hangar_floor, back_z))})
    site_cables.link(sc, "cube_link", "Gland_cube_link", "DryCube/Gland_south")
    power = next(c for c in s.p["cables"] if c["id"] == "power_in")
    site_cables.lead(sc, "power_in", "DryCube/Gland_north", (cx, cz + site_cables.CUBE_GLAND_TIP_M), (0.0, 1.0), tuple(power["path"][1]))
    for id_ in ("plinth", "cube_plinth"):
        x0, x1, _, top, z0, z1 = (v / M for v in element_box(s.els[id_]))
        site_cables.deck(sc, id_, x0, x1, z0, z1, top)
    for name, pos in anchors.items():
        sc.node(name, type_="Marker3D", props={"transform": Xform(origin=pos)})
    sc.write(d / f"{SLUG}.tscn")

    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cameras(s), indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
    write_entry(GROUP, SLUG, {
        "kind": "facility",
        "summary": "Drone bay site: a ribbed concrete hangar on a plinth, open at the front under a deep roof slab, three cradles on a "
                   "charging spine (a survey drone racked in the west one), beacon mast, pinger, work lights, the shared "
                   "dry cube behind it, the glands of its two cables (laid by the game) and a lost drone on the seabed. Static; anchors only.",
        "tags": ["facility", "drone bay", "unmanned", "hangar", "drone", "cradle", "dry cube", "site"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": None},
        "anchors": sorted(anchors),
        "footprint_mm": [32000.0, 27000.0],
        "mount": "the program's site frame: seabed at Y=0, front toward -Z; the lost drone lies off the pad",
        "triangles": triangles,
    })
    return {"slug": SLUG, "triangles": triangles}
