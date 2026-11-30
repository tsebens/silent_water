"""hub_junction: the major hub junction site, an unmanned exterior site (concept #1263, program `program.yaml`).

The largest vault (10 x 6 m, 2.0 m proud), ribbed and half-sunk in the seabed, with the breaker hatch and the
`readout_housing` (standard) on its front (toward -z), seven heavy `cable_gland` (hub size) instances where the feed and the six
trunk lines enter, a `marker_mast` (hub, standing on the vault's roof; its strobe is the part's own node), 21 `route_marker`
instances along the lines (amber on a live line, dead red on the two past `trunk_5`'s break), seven heavy-gauge cable runs and the
`cube_link` conduit, and the shared `dry_cube` on its own plinth at the program's
`include` position, where the sub docks on its roof saddle. The layout is the program's (`cadkit.site.load`); where the
concept art disagrees, the program wins. Static; no script; anchors only.

Frame (site, `facilities`): the program's, metres in the scene (millimetres in CAD), ground at Y=0, front toward -z. The
exterior (vault, hatch, cube plinth, link) and the cables are separate GLBs. The readout and the breaker hatch face -z.
Anchors: every service point by id, `sub_hover` (the docked keel), `sub_dock` (the cube's saddle top) and `beacon`.
"""
import json
import math

import build123d as bd

from cadkit import library, site as cadsite
from cadkit.facility_checks import _envelope, _hits, _march, expect_clear_approach, expect_dock_envelope, expect_grounded
from cadkit.library import entry, note, out_dir, res, scene_path, write_entry
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, prism
from cadkit.tscn import Scene, Xform, rot_y

SLUG, GROUP = "hub_junction", "facilities"
USES: list[str] = ["cable_gland", "marker_mast", "readout_housing", "route_marker", "dry_cube"]
PROGRAM = library.REPO / "assets" / "models" / "facilities" / SLUG / "program.yaml"
M = 1000.0

CAP_T, CAP_OVER = 150.0, 100.0              # the vault's roof cap and how far it overhangs
RIB_W, RIB_T = 300.0, 150.0                 # vault ribs
HATCH_W, HATCH_H = 1600.0, 1000.0            # the breaker hatch leaf
FRAME = 100.0                               # the hatch's dark frame beyond the leaf
LEAF_OUT = 40.0                             # the leaf stands this far proud of the vault front
READOUT_DEPTH = 70.0                        # readout_housing's bezel depth: its outer plane stands this far out of the wall
FRONT_DEPTH = 1500.0                        # clear water in front of a service point
DIVER_W, DIVER_H = 1000.0, 1900.0           # the column a diver needs between vault and cube
LINK_H = 100.0                              # the link conduit's half height on the seabed
BUDGET = 60000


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
    ribs = [bx(x - RIB_W / 2, x + RIB_W / 2, 0.0, top, z0 - RIB_T, z0) for x in (-4500.0, -2500.0, 2500.0, 4500.0)]
    ribs += [bx(xa - RIB_T if xa == x0 else xa, xa if xa == x0 else xa + RIB_T, 0.0, top, -1500.0 - RIB_W / 2, -1500.0 + RIB_W / 2) for xa in (x0, x1)]
    return union([body, cap] + ribs), body


def hatch_parts(s) -> dict[str, bd.Shape]:
    """The breaker hatch on the vault front: a dark frame, the leaf, its handle bar and a lamp per outgoing trunk line (trunk_5, past its
    break, is dead red)."""
    sp = next(p for p in s.p["service_points"] if p["id"] == "breaker_bay")
    x, y, z0 = sp["at"][0] * M, sp["y"] * M, box_of(s, "vault")[4]
    frame = bx(x - HATCH_W / 2 - FRAME, x + HATCH_W / 2 + FRAME, y - HATCH_H / 2 - FRAME, y + HATCH_H / 2 + FRAME, z0 - 15.0, z0)
    leaf = bx(x - HATCH_W / 2, x + HATCH_W / 2, y - HATCH_H / 2, y + HATCH_H / 2, z0 - LEAF_OUT, z0 - 15.0)
    handle = bx(x + HATCH_W / 2 - 280.0, x + HATCH_W / 2 - 180.0, y - 250.0, y + 250.0, z0 - LEAF_OUT - 40.0, z0 - LEAF_OUT)
    lamps = {}
    for k in range(6):
        lx = x - 750.0 + k * 300.0
        lamps[k + 1] = bx(lx - 80.0, lx + 80.0, y + HATCH_H / 2 + FRAME + 70.0, y + HATCH_H / 2 + FRAME + 190.0, z0 - 30.0, z0)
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


def segment(a: tuple[float, float], b: tuple[float, float], r: float) -> bd.Shape:
    length = math.dist(a, b)
    theta = math.degrees(math.atan2(b[0] - a[0], b[1] - a[1]))
    return at(at(prism(6, r, length, rotation_deg=0.0), ry=theta), a[0], r * math.sqrt(3) / 2, a[1])


def lerp(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


def cable_runs(c: dict, gap: float) -> list[list[tuple[float, float]]]:
    """The cable's polyline(s) in mm: one, or two with a `gap` cut centred on `break_at`."""
    pts = [(x * M, z * M) for x, z in c["path"]]
    if "break_at" not in c:
        return [pts]
    bp = (c["break_at"][0] * M, c["break_at"][1] * M)
    best = min(range(len(pts) - 1), key=lambda i: cadsite.seg_dist(bp, pts[i], pts[i + 1]))
    a, b = pts[best], pts[best + 1]
    d = math.dist(a, b)
    t = ((bp[0] - a[0]) * (b[0] - a[0]) + (bp[1] - a[1]) * (b[1] - a[1])) / (d * d)
    return [pts[:best + 1] + [lerp(a, b, t - gap / 2 / d)], [lerp(a, b, t + gap / 2 / d)] + pts[best + 1:]]


def cables(s) -> tuple[bd.Shape, dict[str, list[list[tuple[float, float]]]]]:
    segs, info = [], {}
    for c in s.p["cables"]:
        if c["to"] != "offsite":
            continue
        r = c["gauge_m"] * M / 2
        rs = cable_runs(c, 900.0)
        info[c["id"]] = rs
        for run in rs:
            segs += [segment(a, b, r) for a, b in zip(run, run[1:])]
    return union(segs), info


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
    gland, mast_e, readout, marker, cube = (entry(k) for k in ("cable_gland", "marker_mast", "readout_housing", "route_marker", "dry_cube"))
    cube_mod = library.scene_module("dry_cube")

    vault, vault_body = vault_parts(s)
    hatch = hatch_parts(s)
    plinth = cube_plinth(s)
    pole, head, face = work_light(s)
    conduit = link_conduit(s, next(c for c in s.p["cables"] if c["id"] == "cube_link"))
    cable_shape, runs = cables(s)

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
    mproxy = column(8, mast.r * M, mast.base * M, mast.top * M, mast.at[0] * M, mast.at[1] * M)
    expect_grounded(mproxy, "marker mast, on the vault roof", ground_y=box_of(s, "vault")[3])
    markers = [e for e in s.els.values() if e.role == "marker"]
    mk_proxy = {e.id: column(8, e.r * M, 0.0, e.height * M, e.at[0] * M, e.at[1] * M) for e in markers}
    for i, shp in mk_proxy.items():
        expect_grounded(shp, f"route marker {i}")
    glands = [e for e in s.els.values() if e.id.startswith("gland_")]
    for e in glands:
        expect(abs(e.r * M - 1430.0) <= 1, f"{e.id}'s radius {e.r} m is not the cable_gland_hub's 1.43 m")
        expect_grounded(column(8, e.r * M, 0.0, e.height * M, e.at[0] * M, e.at[1] * M), f"gland {e.id}")
    expect(len(glands) == 7 and len(markers) == 21, f"{len(glands)} glands and {len(markers)} markers; the site has 7 and 21")
    expect(sum(1 for e in markers if "dead" in e.tags) == 2, "two markers past trunk_5's break are dead")

    # service points: the working height band, fits the vault, and clear water in front
    lo_m, hi_m = (v * M for v in s.c["service_height_m"])
    obstacles = {"vault": vault, "cube_plinth": plinth, "cube_chamber": prog_box(s, "cube_chamber"), "cube_lock": prog_box(s, "cube_lock"),
                 "cube_link": conduit, "cables": cable_shape, "mast": mproxy,
                 **{f"gland {e.id}": column(8, e.r * M, 0.0, e.height * M, e.at[0] * M, e.at[1] * M) for e in glands},
                 **{f"marker {i}": shp for i, shp in mk_proxy.items()}}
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

    # every cable leaves at its gland, and the gauge is the heavy one (feed 0.83 m, trunks 0.55 m)
    for c in s.p["cables"]:
        if c["to"] != "offsite":
            continue
        ge = s.els[c["from"]]
        sx, sz = runs[c["id"]][0][0]
        expect(math.hypot(sx - ge.at[0] * M, sz - ge.at[1] * M) <= 1.0, f"cable {c['id']} leaves at ({sx:.0f}, {sz:.0f}) mm, not at {c['from']} ({ge.at[0] * M:.0f}, {ge.at[1] * M:.0f})")
        expect(c["gauge_m"] >= 0.55, f"cable {c['id']} is {c['gauge_m']} m; the hub's are heavy-gauge (0.55 m or more)")
    expect(sum(1 for c in s.p["cables"] if c["to"] == "offsite") == 7, "the hub has seven cable runs besides cube_link")

    # cube_link meets the vault and the cube
    expect(conduit.distance_to(vault_body) <= 25.0, "cube_link meets the vault")
    expect(conduit.distance_to(prog_box(s, "cube_chamber")) <= 25.0, "cube_link meets the cube's chamber")
    expect_grounded(conduit, "cube_link conduit")

    # the cube instance: its footprint and saddle land on the program's
    ce, saddle = s.els["cube_chamber"], s.els["cube_dock_saddle"]
    cx, cz = ce.centre()
    cube_y = ce.base
    docked = cube_mod.anchors_m()["dock_saddle"]
    expect(abs(cx - 0.0) <= 0.01 and abs(cz - (-8.1)) <= 0.01, f"the cube stands at ({cx:.2f}, {cz:.2f}) m, not the program's include [0, -8.1]")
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
    expect_clear_approach((ap["from"][0] * M, top, ap["from"][1] * M), (hx * M, top, hz * M), under, what="hub junction", heading=heading)

    # ---- files ----
    ext_solids = [Solid(vault, "concrete"), Solid(plinth, "concrete_dark"), Solid(hatch["frame"], "trim_black"),
                  Solid(hatch["leaf"], "infra_metal"), Solid(hatch["handle"], "infra_metal_light"),
                  Solid(hatch["lamps"][1] + hatch["lamps"][2] + hatch["lamps"][3] + hatch["lamps"][4] + hatch["lamps"][6], "infra_lamp_amber"),
                  Solid(hatch["lamps"][5], "infra_lamp_red"), Solid(conduit, "trim_black"),
                  Solid(pole, "concrete_dark"), Solid(head, "infra_metal"), Solid(face, "lamp_work")]
    ext = export_solids_glb(ext_solids, d / f"{SLUG}_exterior.glb", "HubJunctionExterior")
    cab = export_solids_glb([Solid(cable_shape, "infra_metal")], d / f"{SLUG}_cables.glb", "HubJunctionCables")
    parts = len(glands) * gland["sizes"]["hub"]["triangles"] + mast_e["triangles"] + readout["triangles"] + len(markers) * marker["triangles"]
    triangles = ext["triangles"] + cab["triangles"] + parts
    expect(triangles <= BUDGET, f"{triangles} triangles including the parts; the facilities budget is {BUDGET} (the cube is its own scene)")

    sc = Scene("HubJunction", script=None)
    sc.node("Exterior", instance=ext["glb"])
    sc.node("Cables", instance=cab["glb"])
    sc.node("DryCube", instance=scene_path("dry_cube"), props={"transform": Xform(origin=(cx, cube_y, cz))})
    for e in sorted(glands, key=lambda e: e.id):
        sc.node("Gland_" + e.id.removeprefix("gland_"), instance=gland["sizes"]["hub"]["scene"],
                props={"transform": Xform(origin=(e.at[0], 0.0, e.at[1]))})
    mx, mz = mast.at
    sc.node("MarkerMast", instance=mast_e["scene"].replace("marker_mast_trunk", "marker_mast_hub"), props={"transform": Xform(origin=(mx, mast.base, mz))})
    rm_dir = marker["scene"].rsplit("/", 1)[0]
    for e in markers:
        kind = "red" if "dead" in e.tags else "amber"
        sc.node("Marker_" + e.id.removeprefix("marker_"), instance=f"{rm_dir}/route_marker_{kind}.tscn",
                props={"transform": Xform(origin=(e.at[0], 0.0, e.at[1]))})
    rp = next(p for p in s.p["service_points"] if p["id"] == "readout")
    rx, ry, rz = rp["at"][0], rp["y"], rp["at"][1] - READOUT_DEPTH / M
    sc.node("Readout", instance=readout["scene"],
            props={"transform": Xform(rot_y(180.0), (rx, ry, rz))})
    anchors = {p["id"]: (p["at"][0], p["y"], p["at"][1]) for p in s.p["service_points"] if p["element"] == "vault"}
    anchors["sub_hover"] = (hx, keel, hz)
    anchors["sub_dock"] = (saddle.centre()[0], saddle.top, saddle.centre()[1])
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
        "summary": "Major hub junction site: the largest ribbed concrete vault (10 x 6 m) half-sunk in the seabed with a breaker hatch (six line lamps, the "
                   "dead one red) and a readout_housing on its front, seven hub cable_gland instances, a marker mast on the roof with its strobe, 21 route_marker "
                   "instances (amber live, red past trunk_5's break), seven heavy-gauge armoured cable runs (trunk_5 cut), the cube_link conduit and the shared "
                   "dry_cube on its plinth in front, where the sub docks on the roof saddle. Static; anchors only.",
        "tags": ["facility", "hub junction", "junction", "unmanned", "site", "vault", "breaker", "readout", "route marker", "dry cube"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": None},
        "anchors": sorted(anchors),
        "footprint_mm": [165000.0, 91000.0],
        "mount": "the program's site frame: seabed at Y=0, front toward -z; the vault is half-sunk (base at -1 m)",
        "uses": USES,
        "triangles": triangles,
    })
    return {"slug": SLUG, "triangles": triangles}
