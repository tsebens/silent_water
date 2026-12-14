"""sensor_array: the Raindrop sensor array, an unmanned exterior site (concept #1049, program `program.yaml`).

A ribbed concrete node vault on its plinth, a cable bay, a beacon mast with a pinger body and a red beacon, two work
lights, six `sensor_post` instances in a fan, armoured cables along the program's paths (`cable_2` is cut at its
`break_at`) and `service_hatch` instances at the four node and cable-bay service points. The layout is the program's
(`cadkit.site.load`); where the concept art disagrees, the program wins. Static; no script; anchors only.

The node building (plinth, node vault, cable bay) is the baked model `node/sensor_array_node.tscn` (#2427): a kiln
program built and baked by `tools/structure_kit/structure.py` (`sensor_array_node` in its manifest). The node, plinth
and cable-bay solids here are the massing the checks measure; the baked building must stay within `NODE_FIT` of them.
The scene's `Exterior` holds it as `Building`, beside `Site` (the mast, the hatch dressing, the lamps, the work lights).

Frame (site, `facilities`): the program's, metres, ground at Y=0, front toward -z. The scene's exterior and cables are
separate GLBs (the cables, being on the seabed, can be broken off as an objective variant). Posts and hatches are
instances of the facility parts: each post is turned 180 degrees about Y so its pod hatch faces the front (-z).
Anchors: every service point by id, `node`, `sub_hover` (at the sub's keel, where a diver leaves) and `beacon` (the top
of the mast). CAD dimensions are in millimetres; the scene is in metres.
"""
import json
import math

import build123d as bd

from cadkit import library, site as site_mod
from cadkit.facility_checks import expect_grounded
from cadkit.library import entry, note, out_dir, res, write_entry
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, prism, read_glb
from cadkit.tscn import Scene, Xform, rot_y

SLUG, GROUP = "sensor_array", "facilities"
USES: list[str] = ["sensor_post", "service_hatch"]
PROGRAM = "assets/models/facilities/sensor_array/program.yaml"

NODE_SCENE = "res://assets/models/facilities/sensor_array/node/sensor_array_node.tscn"
NODE_GLB = library.REPO / "assets" / "models" / "facilities" / SLUG / "node" / "sensor_array_node.glb"
NODE_FIT = 250.0                            # how far (mm) the baked node building's bounds may differ from its massing's
RIB_W, RIB_T = 300.0, 200.0                 # node ribs: this wide, standing this far proud of the body
CABLE_R = 120.0                             # armoured cable: hexagonal, corner radius
CABLE_Z = CABLE_R * math.sqrt(3) / 2        # its half height, so it lies on the ground
CABLE_GAP = 900.0                           # the cut in cable_2
FOOT_R = 1500.0                             # the sensor post's foot (its own scene)
POST_R, POST_H = 900.0, 5000.0
HATCH_W, HATCH_H = 1000.0, 800.0
HATCH_OUT = 10.0                            # a hatch stands this far proud of the wall it is set in
FRONT_DEPTH = 1500.0                        # clear water in front of a service point
BUDGET = 60000
FACE_DIR = {"south": (0.0, -1.0), "north": (0.0, 1.0), "east": (1.0, 0.0), "west": (-1.0, 0.0)}
FACE_YAW = {"south": 180.0, "north": 0.0, "east": 90.0, "west": -90.0}   # the hatch's outer face is +Z


def bx(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float) -> bd.Shape:
    b = bd.Box(x1 - x0, y1 - y0, z1 - z0, align=(bd.Align.MIN, bd.Align.MIN, bd.Align.MIN))
    return b.moved(bd.Location((x0, y0, z0)))


def column(sides: int, r: float, y0: float, y1: float, x: float, z: float) -> bd.Shape:
    """A vertical prism with an explicit side count, corner radius r, standing from y0 to y1 at (x, z)."""
    p = at(prism(sides, r, y1 - y0, rotation_deg=0.0), rx=-90.0)
    return at(p, x, y0, z)


def fuse(shapes: list[bd.Shape]) -> bd.Shape:
    out = shapes[0]
    for s in shapes[1:]:
        out = out + s
    return out


def mm(v: float) -> float:
    return v * 1000.0


class Layout:
    """The program in millimetres, by id."""

    def __init__(self) -> None:
        self.site = site_mod.load(library.REPO / PROGRAM)
        self.failures, _ = site_mod.check(self.site)
        self.p = self.site.p
        self.el = {e["id"]: e for e in self.p["elements"]}
        self.keel_m = self.site.keel_y

    def box(self, id_: str) -> tuple[float, float, float, float, float, float]:
        e = self.el[id_]
        x0, x1, z0, z1 = (mm(v) for v in e["box"])
        y0 = mm(e.get("base_y", 0.0))
        return x0, x1, y0, y0 + mm(e["height"]), z0, z1

    def cyl(self, id_: str) -> tuple[float, float, float, float, float]:
        e = self.el[id_]
        (x, z), r = e["cylinder"]["at"], e["cylinder"]["radius"]
        y0 = mm(e.get("base_y", 0.0))
        return mm(x), mm(z), mm(r), y0, y0 + mm(e["height"])

    def posts(self) -> list[tuple[str, float, float]]:
        return [(i, mm(e["cylinder"]["at"][0]), mm(e["cylinder"]["at"][1])) for i, e in self.el.items() if e.get("role") == "post"]


def node_body(L: Layout) -> tuple[bd.Shape, bd.Shape]:
    """(the node vault with its ribs and roof cap, the node's body alone)."""
    x0, x1, y0, y1, z0, z1 = L.box("node")
    cap_t = 200.0
    body = bx(x0, x1, y0 - 20.0, y1 - cap_t, z0, z1)
    cap = bx(x0 - 200.0, x1 + 200.0, y1 - cap_t, y1, z0 - 200.0, z1 + 200.0)
    ribs = []
    top = y1 - cap_t
    for x in (-3300.0, -1500.0, 1500.0, 3300.0):        # on the front and back faces, clear of the hatches
        for z, s in ((z0, -1), (z1, 1)):
            ribs.append(bx(x - RIB_W / 2, x + RIB_W / 2, y0, top, z - RIB_T if s < 0 else z, z if s < 0 else z + RIB_T))
    for z in (-2300.0, -1200.0, 1200.0, 2300.0):        # on the east face
        ribs.append(bx(x1, x1 + RIB_T, y0, top, z - RIB_W / 2, z + RIB_W / 2))
    for z in (-2300.0, 2300.0):                         # on the west face, above the cable bay it meets
        ribs.append(bx(x0 - RIB_T, x0, y0, top, z - RIB_W / 2, z + RIB_W / 2))
    return fuse([body, cap] + ribs), body


def plinth(L: Layout) -> bd.Shape:
    x0, x1, y0, y1, z0, z1 = L.box("node_plinth")
    p = bx(x0, x1, y0, y1, z0, z1)
    return bd.chamfer(p.faces().sort_by(bd.Axis.Y)[-1].edges(), 80.0)


def cable_bay(L: Layout) -> bd.Shape:
    x0, x1, y0, y1, z0, z1 = L.box("cable_bay")
    body = bx(x0, x1, y0 - 20.0, y1, z0, z1)
    straps = [bx(x0 - 60.0, x1, y0, y1, z - 100.0, z + 100.0) for z in (-1200.0, 1200.0)]
    return fuse([body] + straps)


def face_box(sp: dict, w: float, y0: float, y1: float, out0: float, out1: float) -> bd.Shape:
    """A slab on the wall of a service point's face: w wide about the point, y0..y1, standing out0..out1 from the wall."""
    x, z = mm(sp["at"][0]), mm(sp["at"][1])
    dx, dz = FACE_DIR[sp["faces"]]
    if dz:
        zs = sorted((z + dz * out0, z + dz * out1))
        return bx(x - w / 2, x + w / 2, y0, y1, zs[0], zs[1])
    xs = sorted((x + dx * out0, x + dx * out1))
    return bx(xs[0], xs[1], y0, y1, z - w / 2, z + w / 2)


def hatch_dressing(L: Layout) -> tuple[bd.Shape, bd.Shape]:
    """(dark surround plates behind each node/cable-bay hatch, big amber lamp bars above them). Local to this site, so the
    shared service_hatch part is untouched: the frame reads dark against the concrete and the lamp is large."""
    plates, bars = [], []
    for sp in L.p["service_points"]:
        if sp["element"].startswith("post"):
            continue
        y = mm(sp["y"])
        plates.append(face_box(sp, HATCH_W + 260.0, y - HATCH_H / 2 - 130.0, y + HATCH_H / 2 + 130.0, 0.0, 8.0))
        bars.append(face_box(sp, 1250.0, y + HATCH_H / 2 + 190.0, y + HATCH_H / 2 + 390.0, 0.0, 25.0))
    return fuse(plates), fuse(bars)


def post_lamps(L: Layout) -> tuple[bd.Shape, bd.Shape]:
    """(amber collars round each post's head, amber bars on each post's pod face above the hatch). The posts face -z."""
    collars, bars = [], []
    for _, x, z in L.posts():
        collars.append(column(16, POST_R + 50.0, 4250.0, 4600.0, x, z))
        bars.append(bx(x - 550.0, x + 550.0, 2150.0, 2350.0, z - POST_R - 25.0, z - POST_R + 10.0))
    return fuse(collars), fuse(bars)


def mast_parts(L: Layout) -> tuple[bd.Shape, bd.Shape, bd.Shape, bd.Shape, bd.Shape]:
    """(mast, pinger body, amber ring, beacon, pinger dark band)."""
    x, z, r, y0, y1 = L.cyl("node_mast")
    mast = column(8, r, y0, y1, x, z)
    pinger = column(8, 550.0, 9600.0, 10800.0, x, z)
    band = column(8, 565.0, 10100.0, 10250.0, x, z)
    ring = column(8, 420.0, 12600.0, 12750.0, x, z)
    bx_, bz_, br, by0, by1 = L.cyl("beacon")
    beacon = column(8, br, by0, by1, bx_, bz_)
    return mast, pinger, ring, beacon, band


def work_light(L: Layout, id_: str) -> tuple[bd.Shape, bd.Shape, bd.Shape]:
    """(pole and foot, lamp head, the lamp face). The lamp faces the node (+z)."""
    x, z, r, y0, y1 = L.cyl(id_)
    foot = column(8, 500.0, y0, y0 + 150.0, x, z)
    pole = column(8, r, y0 + 150.0, y1 - 400.0, x, z)
    head = bx(x - 350.0, x + 350.0, y1 - 400.0, y1, z - 250.0, z + 250.0)
    face = bx(x - 300.0, x + 300.0, y1 - 360.0, y1 - 40.0, z + 250.0, z + 280.0)
    return foot + pole, head, face


def cable_polyline(L: Layout, c: dict) -> list[tuple[float, float]]:
    return [(mm(x), mm(z)) for x, z in c["path"]]


def segment(a: tuple[float, float], b: tuple[float, float]) -> bd.Shape:
    """One armoured cable run lying on the ground from a to b (mm in plan)."""
    length = math.dist(a, b)
    theta = math.degrees(math.atan2(b[0] - a[0], b[1] - a[1]))
    s = at(prism(6, CABLE_R, length, rotation_deg=0.0), ry=theta)
    return at(s, a[0], CABLE_Z, a[1])


def lerp(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


def runs(L: Layout, c: dict, foot_at: tuple[float, float] | None) -> list[list[tuple[float, float]]]:
    """The cable's polylines in mm: one run, or two with the cut where the program puts `break_at`."""
    pts = cable_polyline(L, c)
    if foot_at is not None:                    # end inside the post's foot, not at its axis
        a, b = pts[-2], pts[-1]
        d = math.dist(a, b)
        pts[-1] = lerp(a, b, (d - 1200.0) / d)
    if "break_at" not in c:
        return [pts]
    bp = (mm(c["break_at"][0]), mm(c["break_at"][1]))
    best = min(range(len(pts) - 1), key=lambda i: site_mod.seg_dist(bp, pts[i], pts[i + 1]))
    a, b = pts[best], pts[best + 1]
    t = ((bp[0] - a[0]) * (b[0] - a[0]) + (bp[1] - a[1]) * (b[1] - a[1])) / (math.dist(a, b) ** 2)
    d = math.dist(a, b)
    lo, hi = lerp(a, b, t - CABLE_GAP / 2 / d), lerp(a, b, t + CABLE_GAP / 2 / d)
    return [pts[:best + 1] + [lo], [hi] + pts[best + 1:]]


def cable_solids(L: Layout) -> tuple[list[Solid], dict[str, list[bd.Shape]], dict]:
    """(solids, each cable's segment shapes by id, details for the checks)."""
    shapes: dict[str, list[bd.Shape]] = {}
    joints: list[bd.Shape] = []
    info: dict = {"runs": {}, "risers": []}
    bay = L.box("cable_bay")
    posts = {i: (x, z) for i, x, z in L.posts()}
    risers: dict[float, bd.Shape] = {}
    for c in L.p["cables"]:
        foot = posts.get(c["to"])
        rs = runs(L, c, foot)
        info["runs"][c["id"]] = rs
        segs: list[bd.Shape] = []
        for r in rs:
            for a, b in zip(r, r[1:]):
                segs.append(segment(a, b))
            joints += [column(6, CABLE_R, 0.0, 2 * CABLE_Z, p[0], p[1]) for p in r[1:-1]]
        shapes[c["id"]] = segs
        start = rs[0][0]
        risers.setdefault(start, column(6, CABLE_R * 1.3, 0.0, bay[2] + 150.0, start[0], start[1]))
    info["risers"] = risers
    parts = [s for segs in shapes.values() for s in segs] + joints + list(risers.values())
    return [Solid(fuse(parts), "infra_metal")], shapes, info


def wall_point(L: Layout, sp: dict) -> tuple[float, float, float]:
    """A service point in mm: x, the hatch centre's y, z."""
    return mm(sp["at"][0]), mm(sp["y"]), mm(sp["at"][1])


def front_volume(sp: dict) -> bd.Shape:
    """The water a diver needs in front of a service point: hatch-sized, FRONT_DEPTH deep, from just off the hatch."""
    x, y, z = wall_point(None, sp)
    dx, dz = FACE_DIR[sp["faces"]]
    start, end = HATCH_OUT + 20.0, FRONT_DEPTH
    wx = HATCH_W / 2 if dz else end
    wz = HATCH_W / 2 if dx else end
    cx0, cx1 = (x - HATCH_W / 2, x + HATCH_W / 2) if dz else sorted((x + dx * start, x + dx * end))
    cz0, cz1 = (z - HATCH_W / 2, z + HATCH_W / 2) if dx else sorted((z + dz * start, z + dz * end))
    return bx(cx0, cx1, y - HATCH_H / 2, y + HATCH_H / 2, cz0, cz1)


def hits(obstacles: dict[str, bd.Shape], volume: bd.Shape) -> list[str]:
    vlo, vhi = bbox_mm(volume)
    out = []
    for name, shape in obstacles.items():
        lo, hi = bbox_mm(shape)
        if any(lo[i] >= vhi[i] or hi[i] <= vlo[i] for i in range(3)):
            continue
        common = shape.intersect(volume)
        if common and sum(c.volume for c in common) > 1.0:
            out.append(name)
    return out


def hatch_place(sp: dict) -> Xform:
    """The hatch's Xform: its Centre (0.4 m up its own frame) at the point's y, its outer face on the wall."""
    x, y, z = sp["at"][0], sp["y"], sp["at"][1]
    dx, dz = FACE_DIR[sp["faces"]]
    h = HATCH_OUT / 1000.0
    return Xform(rot_y(FACE_YAW[sp["faces"]]), (x + dx * h, y - HATCH_H / 2000.0, z + dz * h))


def checks(L: Layout, ext: dict[str, bd.Shape], cables: dict[str, list[bd.Shape]], info: dict) -> float:
    """Every geometric constraint of the brief, measured on what was built. Returns the sub_hover anchor's y (m)."""
    expect(not L.failures, f"cadkit site reports problems on the program: {L.failures}")
    # grounded: plinth and work lights on the seabed, posts (their proxies) on the seabed, the mast on the node's roof
    expect_grounded(ext["plinth"], "node plinth")
    for n in ("work_light_w", "work_light_e"):
        expect_grounded(ext[n], f"work light {n}")
    posts = L.posts()
    proxies: dict[str, bd.Shape] = {}
    for i, x, z in posts:
        proxies[i] = column(16, POST_R, 0.0, POST_H, x, z)
        expect_grounded(proxies[i], f"sensor post {i}")
        foot = column(8, FOOT_R, 0.0, 300.0, x, z)
        proxies[i + "_foot"] = foot
        expect(abs(bbox_mm(foot)[0][1]) <= 0.01, f"post {i} foot stands on the ground")
    nx0, nx1, ny0, ny1, nz0, nz1 = L.box("node")
    expect_grounded(ext["mast"], "beacon mast, standing on the node roof", ground_y=ny1)
    expect(bbox_mm(ext["node"])[1][1] <= ny1 + 0.01 and abs(bbox_mm(ext["node"])[1][1] - ny1) <= 0.01, "the node's roof is the program's height")
    expect(abs(bbox_mm(ext["mast"])[0][0] + bbox_mm(ext["mast"])[1][0] - 2 * 2500.0) <= 1.0, "the mast is at the program's x")
    # the node is the program's footprint (its roof cap overhangs)
    lo, hi = bbox_mm(ext["node_body"])
    expect(abs(lo[0] - nx0) <= 1 and abs(hi[0] - nx1) <= 1 and abs(lo[2] - nz0) <= 1 and abs(hi[2] - nz1) <= 1, "node body is the program's footprint")
    # post spacing
    least = min(math.dist((a[1], a[2]), (b[1], b[2])) for k, a in enumerate(posts) for b in posts[k + 1:])
    need = mm(L.p["clearances"]["post_spacing_m"])
    expect(least >= need, f"nearest sensor posts are {least:.0f} mm apart; the array needs {need:.0f}")
    # cable ends: every cable starts at a riser that meets the cable bay; every post cable ends in its post's foot
    bay = ext["cable_bay"]
    bb = L.box("cable_bay")
    for c in L.p["cables"]:
        start = info["runs"][c["id"]][0][0]
        expect(abs(start[0] - bb[0]) <= 1.0 and bb[4] - 1.0 <= start[1] <= bb[5] + 1.0, f"{c['id']} starts at the cable bay's face")
        riser = info["risers"][start]
        expect(riser.distance_to(bay) <= 1.0, f"{c['id']}'s riser meets the cable bay")
        end = info["runs"][c["id"]][-1][-1]
        to = c["to"]
        if to in {i for i, _, _ in posts}:
            px, pz = next((x, z) for i, x, z in posts if i == to)
            expect(math.dist(end, (px, pz)) <= FOOT_R - 100.0, f"{c['id']} ends {math.dist(end, (px, pz)):.0f} mm from {to}'s axis, inside its foot")
            foot = proxies[to + "_foot"]
            expect(min(s.distance_to(foot) for s in cables[c["id"]][-1:]) <= 1.0, f"{c['id']}'s end meets {to}'s foot")
    # the cut: cable_2 is two runs, a gap apart, on the program's break
    cut = info["runs"]["cable_2"]
    expect(len(cut) == 2, "cable_2 is cut")
    gap = math.dist(cut[0][-1], cut[1][0])
    expect(abs(gap - CABLE_GAP) <= 1.0, f"cable_2's cut is {gap:.0f} mm wide, the break is {CABLE_GAP:.0f}")
    bk = (mm(L.p["cables"][1]["break_at"][0]), mm(L.p["cables"][1]["break_at"][1]))
    mid = ((cut[0][-1][0] + cut[1][0][0]) / 2, (cut[0][-1][1] + cut[1][0][1]) / 2)
    expect(math.dist(mid, bk) <= 200.0, f"cable_2's cut is {math.dist(mid, bk):.0f} mm from the program's break_at")
    # keel clearance under the sub's hover point: structures (not the cables on the seabed) leave 2.0 m below the keel
    hx, hz = (mm(v) for v in L.p["sub_hover"]["at"])
    sub = L.p["site"]["sub"]
    half_l, half_w = mm(sub["length_m"]) / 2, mm(sub["width_m"]) / 2
    foot_print = bx(hx - half_l, hx + half_l, 0.0, 30000.0, hz - half_w, hz + half_w)
    keel = mm(L.keel_m)
    clear = mm(L.p["clearances"]["hover_clear_m"])
    under = hits({k: v for k, v in ext.items() if k not in ("node_body",)}, foot_print)
    tops = {k: bbox_mm(ext[k].intersect(foot_print))[1][1] for k in under}
    expect(not under or max(tops.values()) <= keel - clear + 0.01,
           f"the sub's keel at {keel:.0f} mm has {keel - max(tops.values(), default=0.0):.0f} mm under it ({tops}); it needs {clear:.0f}")
    expect(keel - 2 * CABLE_Z >= clear * 0.85, "the cables on the seabed leave the keel room")
    return keel / 1000.0


def clear_water(L: Layout, obstacles: dict[str, bd.Shape], solid_of: dict[str, str]) -> None:
    for sp in L.p["service_points"]:
        vol = front_volume(sp)
        own = solid_of.get(sp["element"])
        found = hits({k: v for k, v in obstacles.items() if k != own and not k.startswith(sp["element"])}, vol)
        expect(not found, f"service point {sp['id']}: {FRONT_DEPTH / 1000:g} m of clear water in front is blocked by {', '.join(found)}")


def cameras(L: Layout) -> list[dict]:
    out = []
    for c in L.p["cameras"]:
        fov = math.degrees(2 * math.atan(math.tan(math.atan(18.0 / c["lens"])) / 1.6))   # 36 mm sensor, 1280 x 800
        out.append({"name": c["id"], "pos": c["pos"], "look_at": c["look"], "fov": round(fov, 1), "light": "sea",
                    "reach": 120 if c["id"] in ("overview", "three_quarter", "approach") else 60})
    return out


def build() -> dict:
    L = Layout()
    d = out_dir(GROUP, SLUG)
    post, hatch = entry("sensor_post"), entry("service_hatch")

    node, node_only = node_body(L)
    base, bay = plinth(L), cable_bay(L)
    mast, pinger, ring, beacon, band = mast_parts(L)
    lw = {n: work_light(L, n) for n in ("work_light_w", "work_light_e")}
    plates, hbars = hatch_dressing(L)
    collars, pbars = post_lamps(L)
    ext_shapes: dict[str, bd.Shape] = {"plinth": base, "node": node, "node_body": node_only, "cable_bay": bay, "mast": mast,
                                       "pinger": pinger, "beacon": beacon}
    for n, (pole, head, face) in lw.items():
        ext_shapes[n] = pole + head + face
    csolids, cable_shapes, info = cable_solids(L)

    obstacles = {k: v for k, v in ext_shapes.items() if k != "node_body"}
    for k, segs in cable_shapes.items():
        for i, s in enumerate(segs):
            obstacles[f"{k}#{i}"] = s
    for i, x, z in L.posts():
        obstacles[i] = column(16, POST_R, 0.0, POST_H, x, z)
        obstacles[i + "_foot"] = column(8, FOOT_R, 0.0, 300.0, x, z)
    keel_m = checks(L, ext_shapes, cable_shapes, info)

    # service points: the hatch's place and the clear water in front of it
    for sp in L.p["service_points"]:
        if sp["element"].startswith("post"):
            continue
        lo, hi = L.box(sp["element"])[2:4]
        centre_y = mm(sp["y"])
        expect(lo <= centre_y - HATCH_H / 2 and centre_y + HATCH_H / 2 <= hi, f"{sp['id']}: its hatch fits within {sp['element']}'s height")
    for sp in L.p["service_points"]:
        near = abs(mm(sp["y"]) - mm(sp["stand_y"]))
        lo_m, hi_m = (mm(v) for v in L.p["clearances"]["service_height_m"])
        expect(lo_m <= near <= hi_m, f"{sp['id']}: hatch centre is {near:.0f} mm above its footing; a diver works {lo_m:.0f}-{hi_m:.0f}")
    clear_water(L, obstacles, {"node": "node", "cable_bay": "cable_bay"})

    # the baked node building (plinth, node, cable bay) stands where the massing does, within NODE_FIT
    built = read_glb(NODE_GLB)
    blo, bhi = ([v * 1000.0 for v in b] for b in built["bounds"])
    mlo, mhi = bbox_mm(fuse([base, node, bay]))
    for ax, name in enumerate("xyz"):
        # the baked plinth goes below the seabed; the massing's stops at it
        lo_ok = blo[ax] <= mlo[ax] + NODE_FIT if ax == 1 else abs(blo[ax] - mlo[ax]) <= NODE_FIT
        expect(lo_ok and abs(bhi[ax] - mhi[ax]) <= NODE_FIT,
               f"the baked node building spans {blo[ax]:.0f}..{bhi[ax]:.0f} mm in {name}; its massing spans {mlo[ax]:.0f}..{mhi[ax]:.0f}: "
               "rebuild it (structure.py build sensor_array_node)")

    glb_ext = export_solids_glb(
        [Solid(mast, "infra_metal"),
         Solid(pinger, "infra_metal_light"), Solid(band, "trim_black"), Solid(ring, "infra_lamp_amber"),
         Solid(beacon, "infra_lamp_red"),
         Solid(plates, "trim_black"), Solid(hbars, "infra_lamp_amber"), Solid(collars, "infra_lamp_amber"), Solid(pbars, "infra_lamp_amber")]
        + [s for n, (pole, head, face) in lw.items() for s in (Solid(pole, "concrete_dark"), Solid(head, "infra_metal"), Solid(face, "lamp_work"))],
        d / f"{SLUG}_site.glb", "SensorArraySite")
    glb_cab = export_solids_glb(csolids, d / f"{SLUG}_cables.glb", "SensorArrayCables")
    n_posts = len(L.posts())
    n_hatch = sum(1 for sp in L.p["service_points"] if not sp["element"].startswith("post"))
    tris = sum(built["surfaces"].values()) + glb_ext["triangles"] + glb_cab["triangles"] + n_posts * post["triangles"] + n_hatch * hatch["triangles"]
    expect(tris <= BUDGET, f"{tris} triangles including the posts and hatches; the facilities budget is {BUDGET}")

    s = Scene("SensorArray", script=None)
    s.node("Exterior")
    s.node("Building", parent="Exterior", instance=NODE_SCENE)
    s.node("Site", parent="Exterior", instance=glb_ext["glb"])
    s.node("Cables", instance=glb_cab["glb"])
    for i, x, z in L.posts():
        s.node(i.replace("post_", "Post"), instance=post["scene"],
               props={"transform": Xform(rot_y(180.0), (x / 1000.0, 0.0, z / 1000.0))})
    for sp in L.p["service_points"]:
        if not sp["element"].startswith("post"):
            s.node("Hatch_" + sp["id"], instance=hatch["scene"], props={"transform": hatch_place(sp)})
    anchors: dict[str, tuple[float, float, float]] = {}
    for sp in L.p["service_points"]:
        anchors[sp["id"]] = (sp["at"][0], sp["y"], sp["at"][1])
    nx0, nx1, ny0, ny1, nz0, nz1 = (v / 1000.0 for v in L.box("node"))
    anchors["node"] = ((nx0 + nx1) / 2, (ny0 + ny1) / 2, (nz0 + nz1) / 2)
    anchors["sub_hover"] = (L.p["sub_hover"]["at"][0], keel_m, L.p["sub_hover"]["at"][1])
    bxm, bzm, _, _, by1 = L.cyl("beacon")
    anchors["beacon"] = (bxm / 1000.0, by1 / 1000.0, bzm / 1000.0)
    for name, pos in anchors.items():
        s.node(name, type_="Marker3D", props={"transform": Xform(origin=pos)})
    s.write(d / f"{SLUG}.tscn")

    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cameras(L), indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
    write_entry(GROUP, SLUG, {
        "kind": "facility",
        "summary": "Sensor array: an unmanned seabed site. A baked, kiln-modelled node building (ribbed concrete vault on a plinth with a steel cable bay), a beacon mast with "
                   "pinger and red beacon, two work lights, six sensor_post instances in a fan, armoured cables (cable_2 cut) and "
                   "service_hatch instances at the node and cable bay. Static; anchors only (service point ids, node, sub_hover, beacon).",
        "tags": ["facility", "sensor array", "unmanned", "site", "node", "sensor post", "cable", "beacon", "raindrop"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": None},
        "anchors": sorted(anchors),
        "footprint_mm": [2 * max(abs(x) for _, x, _ in L.posts()) + 2 * FOOT_R, max(z for _, _, z in L.posts()) - min(z for _, _, z in L.posts()) + 2 * FOOT_R],
        "mount": "the program's site frame: ground at Y=0, front toward -z; sensor posts turned 180 degrees about Y so their pods face the front",
        "uses": USES,
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
