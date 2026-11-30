"""field_junction: the Raindrop field junction, the smallest junction site (concept #1263, program `program.yaml`).

A low concrete vault half-sunk in the seabed (1.4 m proud), three `cable_gland` instances (feed in at the back, out
west and out east), the breaker hatch (`service_hatch`) and the readout (`readout_housing`, field size) on the front
toward -z, a lead socket on the east face, a `marker_mast` with its strobe on the roof, nine `route_marker` posts along
the lines (amber, except the two past the break on `out_e`, which are dead-red) and the armoured cables, cut at the
program's `break_at`. The layout is the program's (`cadkit.site.load`); where the concept art disagrees, the program
wins. Static; no script; anchors only.

Frame (site, `facilities`): the program's, metres, ground at Y=0, front toward -z. The exterior and the cables are
separate GLBs (spec 10.1). CAD dimensions are in millimetres; the scene is in metres.
Anchors: `breaker_bay`, `readout` (facing -z), `lead_socket` (facing +x), `vault` (the roof's centre), `sub_hover` (the
sub's keel) and one `marker_*` per route marker (at its foot, the marker instanced under it).
"""
import json
import math
import re
import struct

import build123d as bd

from cadkit import library, site as site_mod
from cadkit.facility_checks import expect_grounded, expect_opening
from cadkit.library import REPO, entry, note, out_dir, res, write_entry
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, prism
from cadkit.tscn import Scene, Xform, rot_y

SLUG, GROUP = "field_junction", "facilities"
USES: list[str] = ["cable_gland", "service_hatch", "readout_housing", "marker_mast", "route_marker"]
PROGRAM = REPO / "assets" / "models" / "facilities" / "field_junction" / "program.yaml"

CHAMFER = 60.0
RIB_W, RIB_T = 260.0, 90.0                   # vault ribs: this wide, this far proud of the face
PLATE_T = 6.0                                # dark surround plates on the vault face
PLATE_PAD = 130.0                            # surround beyond a part, each side
HATCH_W, HATCH_H = 1000.0, 800.0             # service_hatch footprint
HATCH_OUT = 10.0                             # a part stands this far proud of the wall it is set in
SOCKET_R, SOCKET_D = 175.0, 90.0             # the lead socket: octagonal housing, corner radius (0.35 m across) and depth
SOCKET_RING_R = 120.0                        # its dark bore ring
CABLE_GAP = 900.0                            # the cut in out_e
FRONT_DEPTH = 1500.0                         # clear water in front of a service point
MARKER_H, MARKER_R = 1300.0, 250.0           # route_marker
GLAND_H = 1000.0
BUDGET = 60000
FACE_DIR = {"south": (0.0, -1.0), "north": (0.0, 1.0), "east": (1.0, 0.0), "west": (-1.0, 0.0)}
FACE_YAW = {"south": 180.0, "north": 0.0, "east": 90.0, "west": -90.0}   # a part's outer face is +Z


def mm(v: float) -> float:
    return v * 1000.0


def bx(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, ch: float = 0.0) -> bd.Shape:
    b = bd.Box(x1 - x0, y1 - y0, z1 - z0).moved(bd.Location(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)))
    return bd.chamfer(b.edges(), ch) if ch > 0 else b


def column(sides: int, r: float, y0: float, y1: float, x: float, z: float) -> bd.Shape:
    """A vertical prism, corner radius r, standing from y0 to y1 at (x, z)."""
    return at(at(prism(sides, r, y1 - y0, rotation_deg=0.0), rx=-90.0), x, y0, z)


def fuse(shapes: list[bd.Shape]) -> bd.Shape:
    out = shapes[0]
    for s in shapes[1:]:
        out = out + s
    return out


def glb_bounds_mm(res_path: str) -> tuple[list[float], list[float]]:
    """The POSITION bounds (mm) of a committed GLB, read from its accessors."""
    data = (REPO / res_path.removeprefix("res://")).read_bytes()
    n = struct.unpack_from("<I", data, 12)[0]
    js = json.loads(data[20:20 + n])
    lo, hi = [1e18] * 3, [-1e18] * 3
    for m in js["meshes"]:
        for prim in m["primitives"]:
            a = js["accessors"][prim["attributes"]["POSITION"]]
            lo = [min(x, y) for x, y in zip(lo, a["min"])]
            hi = [max(x, y) for x, y in zip(hi, a["max"])]
    return [v * 1000.0 for v in lo], [v * 1000.0 for v in hi]


class Layout:
    def __init__(self) -> None:
        self.site = site_mod.load(PROGRAM)
        self.failures, _ = site_mod.check(self.site)
        self.p = self.site.p
        self.el = self.site.els
        self.sp = {s["id"]: s for s in self.p["service_points"]}
        self.keel_m = self.site.keel_y

    def box(self, id_: str) -> tuple[float, float, float, float, float, float]:
        e = self.el[id_]
        x0, x1, z0, z1 = (mm(v) for v in e.box)
        return x0, x1, mm(e.base), mm(e.top), z0, z1

    def cyl(self, id_: str) -> tuple[float, float, float, float, float]:
        e = self.el[id_]
        return mm(e.at[0]), mm(e.at[1]), mm(e.r), mm(e.base), mm(e.top)

    def ids(self, role: str) -> list[str]:
        return [i for i, e in self.el.items() if e.role == role]


def face_box(sp: dict, w: float, y0: float, y1: float, out0: float, out1: float, x_off: float = 0.0) -> bd.Shape:
    """A slab on the wall of a service point's face: w wide about the point, y0..y1, standing out0..out1 from the wall."""
    x, z = mm(sp["at"][0]), mm(sp["at"][1])
    dx, dz = FACE_DIR[sp["faces"]]
    if dz:
        zs = sorted((z + dz * out0, z + dz * out1))
        return bx(x + x_off - w / 2, x + x_off + w / 2, y0, y1, zs[0], zs[1])
    xs = sorted((x + dx * out0, x + dx * out1))
    return bx(xs[0], xs[1], y0, y1, z + x_off - w / 2, z + x_off + w / 2)


def vault_parts(L: Layout) -> dict[str, tuple[bd.Shape, str]]:
    """The vault and what is let into it: {name: (shape, palette role)}."""
    x0, x1, y0, y1, z0, z1 = L.box("vault")
    out: dict[str, tuple[bd.Shape, str]] = {}
    out["vault"] = (bx(x0, x1, y0, y1, z0, z1, CHAMFER), "concrete")
    ribs = []
    top = y1 - CHAMFER
    for z in (-1050.0, -450.0):                          # west face, clear of the gland at z 0.75
        ribs.append(bx(x0 - RIB_T, x0, 0.0, top, z - RIB_W / 2, z + RIB_W / 2))
    for x in (-1850.0, 650.0):                           # back face, clear of the glands
        ribs.append(bx(x - RIB_W / 2, x + RIB_W / 2, 0.0, top, z1, z1 + RIB_T))
    for x in (-1850.0, 1850.0):                          # front corners
        ribs.append(bx(x - RIB_W / 2, x + RIB_W / 2, 0.0, top, z0 - RIB_T, z0))
    ribs.append(bx(x1, x1 + RIB_T, 0.0, top, z0 + 80.0, z0 + 80.0 + RIB_W))   # east face, front corner
    out["ribs"] = (fuse(ribs), "concrete_dark")
    # dark surrounds behind the hatch and the readout, so each reads against the concrete
    hb, ro = L.sp["breaker_bay"], L.sp["readout"]
    plates = [face_box(hb, HATCH_W + 2 * PLATE_PAD, mm(hb["y"]) - HATCH_H / 2 - PLATE_PAD / 2, mm(hb["y"]) + HATCH_H / 2 + 80.0, 0.0, PLATE_T)]
    rw, rh = (mm(v) for v in ro["size"])
    plates.append(face_box(ro, rw + 2 * PLATE_PAD, mm(ro["y"]) - rh / 2 - 90.0, mm(ro["y"]) + rh / 2 + 90.0, 0.0, PLATE_T))
    ls = L.sp["lead_socket"]
    sw = mm(ls["size"][0])
    plates.append(face_box(ls, sw + 2 * PLATE_PAD, mm(ls["y"]) - sw / 2 - PLATE_PAD, mm(ls["y"]) + sw / 2 + PLATE_PAD, 0.0, PLATE_T))
    out["surrounds"] = (fuse(plates), "trim_black")
    # the lead socket: an octagonal housing proud of the east face with a dark bore and an amber lamp bar above it
    sx, sz = mm(ls["at"][0]), mm(ls["at"][1])
    housing = at(prism(8, SOCKET_R, SOCKET_D, rotation_deg=0.0), sx + PLATE_T, mm(ls["y"]), sz, ry=90.0)
    bore = at(prism(8, SOCKET_RING_R, 30.0, rotation_deg=0.0), sx + PLATE_T + SOCKET_D, mm(ls["y"]), sz, ry=90.0)
    out["socket"] = (housing, "infra_metal")
    out["socket_bore"] = (bore, "trim_black")
    out["socket_lamp"] = (face_box(ls, 460.0, mm(ls["y"]) + sw / 2 + 40.0, mm(ls["y"]) + sw / 2 + 110.0, PLATE_T, PLATE_T + 25.0), "infra_lamp_amber")
    return out


def segment(a: tuple[float, float], b: tuple[float, float], r: float) -> bd.Shape:
    """One armoured cable run lying on the ground from a to b (mm in plan)."""
    length = math.dist(a, b)
    theta = math.degrees(math.atan2(b[0] - a[0], b[1] - a[1]))
    return at(at(prism(6, r, length, rotation_deg=0.0), ry=theta), a[0], r * math.sqrt(3) / 2, a[1])


def lerp(a: tuple[float, float], b: tuple[float, float], t: float) -> tuple[float, float]:
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


def cable_runs(c: dict) -> list[list[tuple[float, float]]]:
    """The cable's polyline in mm: one run, or two with the cut centred on the program's `break_at`."""
    pts = [(mm(x), mm(z)) for x, z in c["path"]]
    if "break_at" not in c:
        return [pts]
    bp = (mm(c["break_at"][0]), mm(c["break_at"][1]))
    best = min(range(len(pts) - 1), key=lambda i: site_mod.seg_dist(bp, pts[i], pts[i + 1]))
    a, b = pts[best], pts[best + 1]
    d = math.dist(a, b)
    t = ((bp[0] - a[0]) * (b[0] - a[0]) + (bp[1] - a[1]) * (b[1] - a[1])) / d ** 2
    lo, hi = lerp(a, b, t - CABLE_GAP / 2 / d), lerp(a, b, t + CABLE_GAP / 2 / d)
    return [pts[:best + 1] + [lo], [hi] + pts[best + 1:]]


def cables(L: Layout) -> tuple[dict[str, list[bd.Shape]], dict[str, list[list[tuple[float, float]]]]]:
    shapes: dict[str, list[bd.Shape]] = {}
    runs: dict[str, list[list[tuple[float, float]]]] = {}
    for c in L.p["cables"]:
        r = mm(c["gauge_m"]) / 2
        runs[c["id"]] = cable_runs(c)
        shapes[c["id"]] = [segment(a, b, r) for run in runs[c["id"]] for a, b in zip(run, run[1:])]
    return shapes, runs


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


def front_volume(sp: dict, w: float, h: float) -> bd.Shape:
    """The water a diver needs in front of a service point: w wide, h high, FRONT_DEPTH deep, from just off the wall."""
    x, y, z = mm(sp["at"][0]), mm(sp["y"]), mm(sp["at"][1])
    dx, dz = FACE_DIR[sp["faces"]]
    s, e = HATCH_OUT + 20.0, FRONT_DEPTH
    cx0, cx1 = (x - w / 2, x + w / 2) if dz else sorted((x + dx * s, x + dx * e))
    cz0, cz1 = (z - w / 2, z + w / 2) if dx else sorted((z + dz * s, z + dz * e))
    return bx(cx0, cx1, y - h / 2, y + h / 2, cz0, cz1)


def place(sp: dict, dy: float = 0.0) -> Xform:
    """A service point's anchor transform: at the point, +Z out of the face."""
    return Xform(rot_y(FACE_YAW[sp["faces"]]), (sp["at"][0], sp["y"] + dy, sp["at"][1]))


def checks(L: Layout, parts: dict[str, tuple[bd.Shape, str]], cab: dict[str, list[bd.Shape]], runs: dict) -> None:
    """Every geometric constraint of the brief and the arc, measured on what was built. """
    expect(not L.failures, f"cadkit site reports problems on the program: {L.failures}")
    s = {k: v[0] for k, v in parts.items()}
    vault = s["vault"]
    gland_e, hatch_e, ro_e = entry("cable_gland"), entry("service_hatch"), entry("readout_housing")
    # proxies of the instanced parts, from their entries
    glands = {}
    for gid in L.ids("cable_bay"):
        x, z, r, y0, _ = L.cyl(gid)
        expect(abs(gland_e["sizes"]["field"]["radius_mm"] - r) <= 1.0, f"{gid}: the field cable_gland's radius {gland_e['sizes']['field']['radius_mm']:.0f} mm is the program's {r:.0f}")
        glands[gid] = column(16, r, 0.0, GLAND_H, x, z)
    mx, mz, mr, mb, _ = L.cyl("marker_mast")
    mast = column(8, mr, mb, mb + 3500.0, mx, mz)
    markers = {i: column(8, MARKER_R, 0.0, MARKER_H, mm(L.el[i].at[0]), mm(L.el[i].at[1])) for i in L.ids("marker")}

    # the vault: 1.4 m proud, half sunk, the program's footprint
    x0, x1, y0, y1, z0, z1 = L.box("vault")
    lo, hi = bbox_mm(vault)
    expect(abs(hi[1] - 1400.0) <= 0.5, f"the vault stands {hi[1]:.0f} mm proud of the seabed; the brief says 1400")
    expect(abs(lo[1] - y0) <= 0.5 and abs(y0 + 800.0) <= 0.5, "the vault is sunk 800 mm, the program's base")
    expect(abs(lo[0] - x0) <= 1 and abs(hi[0] - x1) <= 1 and abs(lo[2] - z0) <= 1 and abs(hi[2] - z1) <= 1, "the vault is the program's footprint")
    expect_grounded(vault, "vault (half-sunk to the program's base)", ground_y=y0)
    expect_grounded(mast, "marker mast, standing on the vault's roof", ground_y=y1)
    for gid, g in glands.items():
        expect_grounded(g, f"gland {gid}")
    for mid, m in markers.items():
        expect_grounded(m, f"route marker {mid}")

    # service points: working height, clear water in front (measured on the built solids), hatch/readout/socket fit
    lo_m, hi_m = (mm(v) for v in L.p["clearances"]["service_height_m"])
    for sid, sp in L.sp.items():
        near = mm(sp["y"]) - mm(sp.get("stand_y", 0.0))
        expect(lo_m <= near <= hi_m, f"{sid}: its centre is {near:.0f} mm above where the diver hangs; a diver works {lo_m:.0f}-{hi_m:.0f}")
    hb = L.sp["breaker_bay"]
    hy = mm(hb["y"])
    expect(y0 < hy - HATCH_H / 2 and hy + HATCH_H / 2 <= y1, f"the hatch ({hy - HATCH_H / 2:.0f}-{hy + HATCH_H / 2:.0f} mm) fits the vault's proud height")
    expect(abs(hatch_e["footprint_mm"][0] - HATCH_W) <= 1 and abs(hatch_e["footprint_mm"][1] - HATCH_H) <= 1, "service_hatch is 1.0 x 0.8 m")
    obstacles = {**s, **{f"gland {k}": v for k, v in glands.items()}, "mast": mast, **{f"marker {k}": v for k, v in markers.items()}}
    wall = fuse(list(obstacles.values()))
    centre = (mm(hb["at"][0]), hy, mm(hb["at"][1]) - FRONT_DEPTH / 2)
    expect_opening(wall, "breaker hatch", centre, "x", HATCH_W, HATCH_H, sill_y=0.0)
    for sid, sp in L.sp.items():
        w, h = (mm(v) for v in sp["size"]) if "size" in sp else (HATCH_W, HATCH_H)
        found = hits({k: v for k, v in obstacles.items() if k not in ("vault", "ribs", "surrounds", "socket", "socket_bore", "socket_lamp")}, front_volume(sp, w, h))
        expect(not found, f"{sid}: {FRONT_DEPTH / 1000:g} m of clear water in front is blocked by {', '.join(found)}")
    # the readout: the housing's measured face matches the program, and it sits clear of the hatch
    ro = L.sp["readout"]
    rw, rh = (mm(v) for v in ro["size"])
    flo, fhi = glb_bounds_mm("res://assets/models/facility_parts/readout_housing/readout_housing_field_face.glb")
    face_w, face_h = fhi[0] - flo[0], fhi[1] - flo[1]
    expect(abs(face_w - rw) <= 2.0 and abs(face_h - rh) <= 2.0, f"the readout face is {face_w:.0f} x {face_h:.0f} mm; the program says {rw:.0f} x {rh:.0f}")
    expect(abs(rw - 450.0) <= 0.5 and abs(rh - 300.0) <= 0.5, "the program's readout is 0.45 x 0.3 m")
    expect(mm(ro["at"][0]) + ro_e["footprint_mm"][0] / 2 < -HATCH_W / 2, "the readout housing clears the hatch")
    expect(mm(ro["y"]) - ro_e["footprint_mm"][1] / 2 > 0.0 and mm(ro["y"]) + rh / 2 + 100.0 <= y1, "the readout is within the vault's proud height")
    # the lead socket
    ls = L.sp["lead_socket"]
    slo, shi = bbox_mm(s["socket"])
    expect(shi[1] - slo[1] >= mm(ls["size"][0]) * 0.92 - 1.0 and shi[2] - slo[2] >= mm(ls["size"][0]) * 0.92 - 1.0,
           f"the lead socket is {shi[2] - slo[2]:.0f} mm across; the program's is {mm(ls['size'][0]):.0f}")
    # glands and cables: each run starts on its gland's axis, inside the flange, and the cut is on the break
    for c in L.p["cables"]:
        start = runs[c["id"]][0][0]
        g = glands[c["from"]]
        x, z, r, _, _ = L.cyl(c["from"])
        expect(math.dist(start, (x, z)) <= 1.0, f"cable {c['id']} starts {math.dist(start, (x, z)):.0f} mm from gland {c['from']}'s axis")
        expect(cab[c["id"]][0].distance_to(g) <= 1.0, f"cable {c['id']}'s end meets gland {c['from']}")
    cut = runs["out_e"]
    expect(len(cut) == 2, "out_e is cut")
    gap = math.dist(cut[0][-1], cut[1][0])
    expect(abs(gap - CABLE_GAP) <= 1.0, f"out_e's cut is {gap:.0f} mm wide, the break is {CABLE_GAP:.0f}")
    bk = (mm(L.p["cables"][2]["break_at"][0]), mm(L.p["cables"][2]["break_at"][1]))
    mid = ((cut[0][-1][0] + cut[1][0][0]) / 2, (cut[0][-1][1] + cut[1][0][1]) / 2)
    expect(math.dist(mid, bk) <= 200.0, f"out_e's cut is {math.dist(mid, bk):.0f} mm from the program's break_at")
    # live and dead markers: the two past the break are dead, the rest live, and each sits on its run
    dead = [i for i in markers if "dead" in L.el[i].tags]
    expect(len(markers) == 9 and len(dead) == 2, f"{len(markers)} route markers, {len(dead)} dead; the brief says 9 and 2")
    bkm = tuple(L.p["cables"][2]["break_at"])
    for i in markers:
        past = math.dist(L.el[i].at, (0.0, 0.0)) > math.dist(bkm, (0.0, 0.0)) and i.startswith("marker_out_e")
        expect(past == (i in dead), f"{i}: dead exactly when it lies past out_e's break")
    # keel clearance under the sub's hover: whatever stands or lies under the hovering sub leaves the program's clearance
    hx, hz = (mm(v) for v in L.p["sub_hover"]["at"])
    sub = L.p["site"]["sub"]
    half_l, half_w = mm(sub["length_m"]) / 2, mm(sub["width_m"]) / 2
    foot = bx(hx - half_l, hx + half_l, 0.0, 30000.0, hz - half_w, hz + half_w) if L.p["sub_hover"].get("heading", "x") == "x" \
        else bx(hx - half_w, hx + half_w, 0.0, 30000.0, hz - half_l, hz + half_l)
    keel = mm(L.keel_m)
    allo = {**obstacles, **{f"cable {k}#{i}": sh for k, v in cab.items() for i, sh in enumerate(v)}}
    under = hits(allo, foot)
    top = max((bbox_mm(allo[k].intersect(foot))[1][1] for k in under), default=0.0)
    clear = mm(L.p["clearances"]["hover_clear_m"])
    expect(keel - top >= clear - 0.01, f"the sub's keel at {keel:.0f} mm has {keel - top:.0f} mm under it ({under}); the program needs {clear:.0f}")


def cameras(L: Layout) -> list[dict]:
    out = []
    for c in L.p["cameras"]:
        fov = math.degrees(2 * math.atan(18.0 / c["lens"] / 1.6))
        out.append({"name": c["id"], "pos": c["pos"], "look_at": c["look"], "fov": round(fov, 1), "light": "sea",
                    "reach": 150 if c["id"] in ("overview", "three_quarter", "approach", "along_line") else 60})
    return out


def build() -> dict:
    L = Layout()
    d = out_dir(GROUP, SLUG)
    gland, hatch, readout = entry("cable_gland"), entry("service_hatch"), entry("readout_housing")
    mast, marker = entry("marker_mast"), entry("route_marker")
    parts = vault_parts(L)
    cab, runs = cables(L)
    checks(L, parts, cab, runs)

    ext = export_solids_glb([Solid(shape, role) for shape, role in parts.values()], d / f"{SLUG}_exterior.glb", "FieldJunctionExterior")
    lo, hi = ext["bbox_m"]
    L.site.run()
    pad = L.site.pad
    expect(lo[0] >= pad[0] and hi[0] <= pad[1] and lo[2] >= pad[2] and hi[2] <= pad[3], "the exterior stands inside the program's pad")
    cab_glb = export_solids_glb([Solid(fuse([sh for v in cab.values() for sh in v]), "infra_metal")], d / f"{SLUG}_cables.glb", "FieldJunctionCables")
    n_mark = len(L.ids("marker"))
    n_gl = len(L.ids("cable_bay"))
    tris = (ext["triangles"] + cab_glb["triangles"] + n_gl * gland["sizes"]["field"]["triangles"] + hatch["triangles"]
            + 72 + mast["triangles"] + n_mark * marker["triangles"])
    expect(tris <= BUDGET, f"{tris} triangles including the instanced parts; the facilities budget is {BUDGET}")

    s = Scene("FieldJunction", script=None)
    s.node("Exterior", instance=ext["glb"])
    s.node("Cables", instance=cab_glb["glb"])
    for gid in L.ids("cable_bay"):
        e = L.el[gid]
        s.node("Gland_" + gid.removeprefix("gland_"), instance=gland["sizes"]["field"]["scene"],
               props={"transform": Xform(origin=(e.at[0], 0.0, e.at[1]))})
    mx, mz, _, mb, _ = L.cyl("marker_mast")
    s.node("Mast", instance=mast["variants"]["field"], props={"transform": Xform(origin=(mx / 1000.0, mb / 1000.0, mz / 1000.0))})
    hb, ro, ls = L.sp["breaker_bay"], L.sp["readout"], L.sp["lead_socket"]
    s.node("breaker_bay", type_="Marker3D", props={"transform": place(hb)})
    s.node("Hatch", parent="breaker_bay", instance=hatch["scene"],
           props={"transform": Xform(origin=(0.0, -HATCH_H / 2000.0, HATCH_OUT / 1000.0))})
    s.node("readout", type_="Marker3D", props={"transform": place(ro)})
    s.node("Housing", parent="readout", instance=readout["variants"]["field"], props={"transform": Xform(origin=(0.0, 0.0, HATCH_OUT / 1000.0))})
    s.node("lead_socket", type_="Marker3D", props={"transform": place(ls)})
    vx0, vx1, _, vy1, vz0, vz1 = (v / 1000.0 for v in L.box("vault"))
    s.node("vault", type_="Marker3D", props={"transform": Xform(origin=((vx0 + vx1) / 2, vy1, (vz0 + vz1) / 2))})
    s.node("sub_hover", type_="Marker3D", props={"transform": Xform(origin=(L.p["sub_hover"]["at"][0], L.keel_m, L.p["sub_hover"]["at"][1]))})
    for mid in L.ids("marker"):
        e = L.el[mid]
        s.node(mid, type_="Marker3D", props={"transform": Xform(origin=(e.at[0], 0.0, e.at[1]))})
        s.node("Post", parent=mid, instance=marker["variants"]["red" if "dead" in e.tags else "amber"])
    s.write(d / f"{SLUG}.tscn")

    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cameras(L), indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
    write_entry(GROUP, SLUG, {
        "kind": "facility",
        "summary": "Field junction (unmanned): a low concrete vault half-sunk in the seabed (1.4 m proud) with three cable_gland instances, "
                   "the breaker hatch (service_hatch) and readout (readout_housing field) on the front toward -z, a lead socket on the east "
                   "face, a marker_mast with strobe, nine route_marker posts (the two past the break on out_e dead-red) and armoured cables "
                   "cut at the break. Static; anchors only (breaker_bay, readout, lead_socket, vault, sub_hover, marker_*).",
        "tags": ["facility", "junction", "field junction", "unmanned", "site", "vault", "gland", "cable", "marker", "readout", "socket", "raindrop"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": None},
        "anchors": sorted(["breaker_bay", "readout", "lead_socket", "vault", "sub_hover"] + L.ids("marker")),
        "footprint_mm": [4000.0, 3000.0],
        "mount": "the program's site frame: ground at Y=0, front toward -z; needs the flat pad `cadkit site` reports",
        "uses": USES,
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
