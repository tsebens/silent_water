"""trunk_junction: the trunk junction site, an unmanned exterior site (concept #1263, program `program.yaml`).

A low ribbed concrete vault half-sunk in the seabed, with the breaker hatch and the `readout_housing` on its front (toward
-z), five `cable_gland` instances where the feed and the four outgoing lines enter, a `marker_mast` (its strobe is the
part's own node),
the `cube_link` conduit (no cable runs or route markers: the network draws those), and the shared `dry_cube` on its own plinth at the program's
`include` position, where the sub docks on its roof saddle. The layout is the program's (`cadkit.site.load`); where the
concept art disagrees, the program wins. Static; no script; anchors only.

The vault is the baked model (`vault/trunk_junction_vault.tscn`, #2397): modelled in kiln with the structure kit and
baked to concrete (`tools/kiln_kit/`: `structures/trunk_junction.kiln.js`, see its README). The vault solids here are
the massing the checks measure, and the baked vault must stay within `VAULT_FIT` of them.

Frame (site, `facilities`): the program's, metres in the scene (millimetres in CAD), ground at Y=0, front toward -z. The
exterior is the baked vault (`Exterior/Building`) and one GLB of the rest (`Exterior/Site`: hatch, cube plinth, link,
work light). The readout and the breaker hatch face -z.
Anchors: every service point by id, `vault` (the roof's centre), `sub_hover` (the docked keel), `sub_dock` (the cube's saddle top) and `beacon`.
"""
import json
import math

import build123d as bd

from cadkit import library, site as cadsite
from cadkit.facility_checks import _envelope, _hits, _march, expect_clear_approach, expect_dock_envelope, expect_grounded, wall_heading_deg
from cadkit.library import entry, note, out_dir, res, scene_path, write_entry
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, prism, read_glb
from cadkit.tscn import Scene, Xform, rot_y

SLUG, GROUP = "trunk_junction", "facilities"
USES: list[str] = ["cable_gland", "marker_mast", "readout_housing", "dry_cube"]
PROGRAM = library.REPO / "assets" / "models" / "facilities" / SLUG / "program.yaml"
M = 1000.0

CAP_T, CAP_OVER = 150.0, 100.0              # the vault's roof cap and how far it overhangs
RIB_W, RIB_T = 300.0, 150.0                 # vault ribs
HATCH_W, HATCH_H = 1200.0, 900.0            # the breaker hatch leaf
FRAME = 100.0                               # the hatch's dark frame beyond the leaf
LEAF_OUT = 40.0                             # the leaf stands this far proud of the vault front
READOUT_DEPTH = 70.0                        # readout_housing's bezel depth: its outer plane stands this far out of the wall
FRONT_DEPTH = 1500.0                        # clear water in front of a service point
DIVER_W, DIVER_H = 1000.0, 1900.0           # the column a diver needs between vault and cube
LINK_H = 100.0                              # the link conduit's half height on the seabed
BUDGET = 60000
VAULT_SCENE = "res://assets/models/facilities/trunk_junction/vault/trunk_junction_vault.tscn"
VAULT_GLB = library.REPO / "assets" / "models" / "facilities" / SLUG / "vault" / "trunk_junction_vault.glb"
VAULT_FIT = 250.0                           # how far (mm) the baked vault's bounds may differ from the massing vault's
SURROUND = 120.0                            # the baked vault's concrete surround beyond the hatch's dark frame
LAMP_W, LAMP_H, LAMP_OUT = 160.0, 120.0, 30.0   # a line lamp on the vault front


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


def vault_parts(s) -> tuple[bd.Shape, bd.Shape]:
    """(the vault with its roof cap and ribs, the body alone)."""
    x0, x1, y0, y1, z0, z1 = box_of(s, "vault")
    body = bx(x0, x1, y0, y1 - CAP_T, z0, z1)
    cap = bx(x0 - CAP_OVER, x1 + CAP_OVER, y1 - CAP_T, y1, z0 - CAP_OVER, z1 + CAP_OVER)
    top = y1 - CAP_T
    ribs = [bx(x - RIB_W / 2, x + RIB_W / 2, 0.0, top, z0 - RIB_T, z0) for x in (-2750.0, -1100.0, 1100.0, 2750.0)]
    ribs += [bx(xa - RIB_T if xa == x0 else xa, xa if xa == x0 else xa + RIB_T, 0.0, top, -1700.0 - RIB_W / 2, -1700.0 + RIB_W / 2) for xa in (x0, x1)]
    return union([body, cap] + ribs), body


def hatch_parts(s) -> dict[str, bd.Shape]:
    """The breaker hatch on the vault front: a dark frame, the leaf, its handle bar and a lamp per outgoing line (out_3, past its
    break, is dead red). The lamps stand in a column east of the baked vault's concrete surround, line 1 at the top."""
    sp = next(p for p in s.p["service_points"] if p["id"] == "breaker_bay")
    x, y, z0 = sp["at"][0] * M, sp["y"] * M, box_of(s, "vault")[4]
    frame = bx(x - HATCH_W / 2 - FRAME, x + HATCH_W / 2 + FRAME, y - HATCH_H / 2 - FRAME, y + HATCH_H / 2 + FRAME, z0 - 15.0, z0)
    leaf = bx(x - HATCH_W / 2, x + HATCH_W / 2, y - HATCH_H / 2, y + HATCH_H / 2, z0 - LEAF_OUT, z0 - 15.0)
    handle = bx(x + HATCH_W / 2 - 280.0, x + HATCH_W / 2 - 180.0, y - 250.0, y + 250.0, z0 - LEAF_OUT - 40.0, z0 - LEAF_OUT)
    lamps = {}
    lx = x + HATCH_W / 2 + FRAME + SURROUND + 100.0 + LAMP_W / 2
    for k in range(4):
        ly = y + 330.0 - k * 220.0
        lamps[k + 1] = bx(lx - LAMP_W / 2, lx + LAMP_W / 2, ly - LAMP_H / 2, ly + LAMP_H / 2, z0 - LAMP_OUT, z0)
    return {"frame": frame, "leaf": leaf, "handle": handle, "lamps": lamps}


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
    """From the vault's front face over the seabed to the cube plinth, up it and onto the plinth top to the chamber's face."""
    r = c["gauge_m"] * M / 2
    x = c["path"][0][0] * M
    vz = box_of(s, "vault")[4]                                   # vault front (z min)
    pz0, pz1 = box_of(s, "cube_plinth")[4:6]                     # plinth z range: the near edge is pz1
    chamber_z = box_of(s, "cube_chamber")[5]
    top = box_of(s, "cube_plinth")[3]
    run = bx(x - r, x + r, 0.0, 2 * r, pz1, vz + 20.0)
    rise = bx(x - r, x + r, 0.0, top + 2 * r, pz1 - 20.0, pz1 + 2 * r)
    over = bx(x - r, x + r, top, top + 2 * r, chamber_z - 20.0, pz1 + 2 * r)
    return union([run, rise, over])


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
    gland, mast_e, readout, cube = (entry(k) for k in ("cable_gland", "marker_mast", "readout_housing", "dry_cube"))
    cube_mod = library.scene_module("dry_cube")

    vault, vault_body = vault_parts(s)
    hatch = hatch_parts(s)
    plinth = cube_plinth(s)
    pole, head, face = work_light(s)
    conduit = link_conduit(s, next(c for c in s.p["cables"] if c["id"] == "cube_link"))

    # ---- checks ----
    expect_grounded(vault_body, "vault, half-sunk (its base is the program's -1 m)", ground_y=box_of(s, "vault")[2])
    vx0, vx1, vy0, vy1, vz0, vz1 = box_of(s, "vault")
    lo, hi = bbox_mm(vault_body)
    expect(abs(lo[0] - vx0) <= 1 and abs(hi[0] - vx1) <= 1 and abs(lo[2] - vz0) <= 1 and abs(hi[2] - vz1) <= 1 and abs(hi[1] - (vy1 - CAP_T)) <= 1,
           "the vault body is the program's footprint")
    expect(abs(bbox_mm(vault)[1][1] - vy1) <= 1, "the vault's roof is the program's height")
    expect_grounded(plinth, "cube plinth")
    expect_grounded(union([pole, head]), "cube work light", ground_y=box_of(s, "cube_plinth")[3])
    mast = s.els["marker_mast"]
    mproxy = column(8, mast.r * M, 0.0, mast.top * M, mast.at[0] * M, mast.at[1] * M)
    expect_grounded(mproxy, "marker mast")
    glands = [e for e in s.els.values() if e.id.startswith("gland_")]
    for e in glands:
        want = gland["sizes"]["trunk"]["radius_mm"]
        expect(abs(e.r * M - want) <= 1, f"{e.id}'s radius {e.r} m is not the cable_gland_trunk's brim, {want / M:.3f} m")
        expect_grounded(column(8, e.r * M, 0.0, e.height * M, e.at[0] * M, e.at[1] * M), f"gland {e.id}")
    expect(len(glands) == 5, f"{len(glands)} glands; the site has 5")

    # service points: the working height band, fits the vault, and clear water in front
    lo_m, hi_m = (v * M for v in s.c["service_height_m"])
    obstacles = {"vault": vault, "cube_plinth": plinth, "cube_chamber": prog_box(s, "cube_chamber"), "cube_lock": prog_box(s, "cube_lock"),
                 "cube_link": conduit, "mast": mproxy,
                 **{f"gland {e.id}": column(8, e.r * M, 0.0, e.height * M, e.at[0] * M, e.at[1] * M) for e in glands}}
    for sp in s.p["service_points"]:
        if not sp["element"] == "vault":
            continue
        above = (sp["y"] - sp["stand_y"]) * M
        expect(lo_m <= above <= hi_m, f"{sp['id']}: centre is {above:.0f} mm above the diver's footing; a diver works {lo_m:.0f}-{hi_m:.0f}")
        w, h = (sp["size"][0] * M, sp["size"][1] * M) if "size" in sp else (HATCH_W, HATCH_H)
        cy = sp["y"] * M
        expect(vy0 <= cy - h / 2 and cy + h / 2 <= vy1 - CAP_T, f"{sp['id']}: fits within the vault wall's height")
        cx, cz = sp["at"][0] * M, sp["at"][1] * M
        vol = bx(cx - w / 2, cx + w / 2, cy - h / 2, cy + h / 2, cz - FRONT_DEPTH, cz - READOUT_DEPTH - 20.0)
        others = {k: v for k, v in obstacles.items() if k != "vault"}
        found = _hits(others, vol)
        expect(not found, f"{sp['id']}: {FRONT_DEPTH / M:g} m of clear water in front is blocked by {', '.join(found)}")
        # the vault's own ribs stand out from the wall beside, never in front of, the opening
        expect(not _hits({"vault": vault}, bx(cx - w / 2, cx + w / 2, cy - h / 2, cy + h / 2, cz - FRONT_DEPTH, cz - 150.0 - 20.0)),
               f"{sp['id']}: a vault rib stands in front of its opening")

    # the gap between the vault and the cube is clear for a diver (a 1.0 x 1.9 m column from 0.3 m up: the 0.2 m link conduit is stepped over), walking the gap at x = 0 and beside it, clear of the link
    gap_z0, gap_z1 = box_of(s, "cube_plinth")[5], vz0 - 150.0
    expect(gap_z1 - gap_z0 >= 3000.0 - 160.0, f"the gap between vault front and cube plinth is {gap_z1 - gap_z0:.0f} mm; a diver needs 3 m")
    for cx in (0.0, -1400.0):
        col = bx(cx - DIVER_W / 2, cx + DIVER_W / 2, 300.0, DIVER_H, gap_z0 + 20.0, gap_z1)
        blocked = _hits({k: v for k, v in obstacles.items() if k not in ("vault",)}, col)
        expect(not blocked, f"the gap between vault and cube is blocked at x={cx:.0f} by {', '.join(blocked)}")

    # cube_link meets the vault and the cube
    expect(conduit.distance_to(vault_body) <= 25.0, "cube_link meets the vault")
    expect(conduit.distance_to(prog_box(s, "cube_chamber")) <= 25.0, "cube_link meets the cube's chamber")
    expect_grounded(conduit, "cube_link conduit")

    # the cube instance: its footprint and saddle land on the program's
    ce, saddle = s.els["cube_chamber"], s.els["cube_dock_saddle"]
    cx, cz = ce.centre()
    cube_y = ce.base
    docked = cube_mod.anchors_m()["dock_saddle"]
    expect(abs(cx - 0.0) <= 0.01 and abs(cz - (-7.1)) <= 0.01, f"the cube stands at ({cx:.2f}, {cz:.2f}) m, not the program's include [0, -7.1]")
    expect(abs(cube_y + docked[1] - saddle.top) <= 0.1, f"the cube instance's saddle top is {cube_y + docked[1]:.2f} m; the program's is {saddle.top:.2f}")
    lock = cube_mod.anchors_m()["diver_lock"]
    sp_lock = next(p for p in s.p["service_points"] if p["id"] == "cube_diver_lock")
    expect(math.hypot(cx + lock[0] - sp_lock["at"][0], cz + lock[2] - sp_lock["at"][1]) <= 0.1, "the cube's lock door is at the program's cube_diver_lock")

    # the docked sub: keel on the saddle, nothing in the 10 x 3.8 x 3 m envelope, the approach clear
    hx, hz = s.p["sub_hover"]["at"]
    heading = s.p["sub_hover"].get("heading", "x")
    sub = s.p["site"]["sub"]
    keel = s.keel_y
    expect(s.p["sub_hover"].get("dock", {}).get("from") == "below", "the program's sub no longer docks onto the cube")
    expect(abs(keel - saddle.top) <= 1e-6, "the docked keel is not the saddle's top")
    top = (keel + sub["height_m"]) * M
    under = {k: v for k, v in obstacles.items() if k != "cube_chamber"}
    expect_dock_envelope((hx * M, top, hz * M), under, "the cube's saddle", heading=heading)
    ap = s.p["approach"]
    expect_clear_approach((ap["from"][0] * M, top, ap["from"][1] * M), (hx * M, top, hz * M), under, what="trunk junction", heading=heading)

    # ---- files ----
    # the baked vault stands where the massing does: its bounds are the massing vault's, within VAULT_FIT
    built = read_glb(VAULT_GLB)
    blo, bhi = ([v * M for v in b] for b in built["bounds"])
    mlo, mhi = bbox_mm(vault)
    for ax, name in enumerate("xyz"):
        expect(abs(blo[ax] - mlo[ax]) <= VAULT_FIT and abs(bhi[ax] - mhi[ax]) <= VAULT_FIT,
               f"the baked vault spans {blo[ax]:.0f}..{bhi[ax]:.0f} mm in {name}; its massing spans {mlo[ax]:.0f}..{mhi[ax]:.0f}: "
               "rebuild it from the program (tools/kiln_kit/structures/trunk_junction.kiln.js)")

    ext_solids = [Solid(plinth, "concrete_dark"), Solid(hatch["frame"], "trim_black"),
                  Solid(hatch["leaf"], "infra_metal"), Solid(hatch["handle"], "infra_metal_light"),
                  Solid(hatch["lamps"][1] + hatch["lamps"][2] + hatch["lamps"][4], "infra_lamp_amber"),
                  Solid(hatch["lamps"][3], "infra_lamp_red"), Solid(conduit, "trim_black"),
                  Solid(pole, "concrete_dark"), Solid(head, "infra_metal"), Solid(face, "lamp_work")]
    ext = export_solids_glb(ext_solids, d / f"{SLUG}_site.glb", "TrunkJunctionSite")
    parts = len(glands) * gland["triangles"] + mast_e["triangles"] + readout["triangles"]
    triangles = sum(built["surfaces"].values()) + ext["triangles"] + parts
    expect(triangles <= BUDGET, f"{triangles} triangles including the parts; the facilities budget is {BUDGET} (the cube is its own scene)")

    sc = Scene("TrunkJunction", script=None)
    sc.node("Exterior")
    sc.node("Building", parent="Exterior", instance=VAULT_SCENE)
    sc.node("Site", parent="Exterior", instance=ext["glb"])
    sc.node("DryCube", instance=scene_path("dry_cube"), props={"transform": Xform(origin=(cx, cube_y, cz))})
    for e in sorted(glands, key=lambda e: e.id):
        sc.node("Gland_" + e.id.removeprefix("gland_"), instance=gland["sizes"]["trunk"]["scene"],
                props={"transform": Xform(rot_y(wall_heading_deg(e.at[0], e.at[1], s.els["vault"].bounds())), (e.at[0], 0.0, e.at[1]))})
    mx, mz = mast.at
    sc.node("MarkerMast", instance=mast_e["scene"], props={"transform": Xform(origin=(mx, 0.0, mz))})
    rp = next(p for p in s.p["service_points"] if p["id"] == "readout")
    rx, ry, rz = rp["at"][0], rp["y"], rp["at"][1] - READOUT_DEPTH / M
    sc.node("Readout", instance=readout["scene"],
            props={"transform": Xform(rot_y(180.0), (rx, ry, rz))})
    anchors = {p["id"]: (p["at"][0], p["y"], p["at"][1]) for p in s.p["service_points"] if p["element"] == "vault"}
    anchors["sub_hover"] = (hx, keel, hz)
    anchors["sub_dock"] = (saddle.centre()[0], saddle.top, saddle.centre()[1])
    vx0_, vx1_, _, vy1_, vz0_, vz1_ = box_of(s, "vault")
    anchors["vault"] = ((vx0_ + vx1_) / 2 / M, vy1_ / M, (vz0_ + vz1_) / 2 / M)
    anchors["beacon"] = (mx, s.els["strobe"].top, mz)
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
        "summary": "Trunk junction site: a baked concrete vault (kiln-modelled, portal ribs over chamfered shoulders) half-sunk in the seabed with a breaker hatch (four line lamps, the dead one "
                   "red) and a readout_housing on its front, five cable_gland instances, a marker mast with its strobe, the cube_link conduit and the shared "
                   "dry_cube on its plinth in front, where the sub docks on the roof saddle. Static; anchors only.",
        "tags": ["facility", "trunk junction", "junction", "unmanned", "site", "vault", "breaker", "readout", "dry cube"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": None},
        "anchors": sorted(anchors),
        "footprint_mm": [157000.0, 160000.0],
        "mount": "the program's site frame: seabed at Y=0, front toward -z; the vault is half-sunk (base at -1 m)",
        "uses": USES,
        "triangles": triangles,
    })
    return {"slug": SLUG, "triangles": triangles}
