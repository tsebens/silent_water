"""deterrent_pylon: the Raindrop deterrent pylon, an unmanned monument on a flat pad (brief #1050, program.yaml, #927).

A heavy square plinth, a chamfered and ribbed 12 m column with three buttress fins (north, west, east; the front,
toward -z, is clear), a collar carrying a ring of separate amber lamps, the emitter drum of transducers, the receiver
mast, and two framed service hatches with lamp bars on the south face at a diver's working height. The layout is the
site program's (`cadkit.site.load`); the build measures what it made against it. Static: no script, no behaviour.
The lamps are one small scene (`deterrent_pylon_lamp.glb`) instanced as `Lamp00`..`Lamp15` under `LampRing`, so a
later behaviour can put them out one by one. Anchors (Marker3D, at the program's positions): `CellBay`, `ArmPanel`,
`Emitter`, `LampRing` and `NetworkControl` (the column's centre: the program gives it no position of its own).

Frame: the site frame, metres in Godot (millimetres in CAD): X along the ledge, Y up from the seabed, the front toward -Z.

The tower itself (everything but the lamps) is one baked structure (#2428): a structure-kit program
(tools/structure_kit/structures/deterrent_pylon_tower.kiln.js) built and baked by `structure.py build
deterrent_pylon_tower`, instanced as `Structure`. The solids this script makes are its massing, for the brief's checks,
and are never exported; the build fails if the baked tower's bounds leave the massing's by more than `TOWER_FIT`.
"""
import json
import math
from pathlib import Path

import build123d as bd

from cadkit import facility_checks, site
from cadkit.library import REPO, note, out_dir, res, write_entry
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, prism, read_glb
from cadkit.tscn import Scene, Xform, rot_y

SLUG, GROUP = "deterrent_pylon", "facilities"
USES: list[str] = []
PROGRAM = REPO / "assets" / "models" / "facilities" / SLUG / "program.yaml"
TRIANGLE_BUDGET = 60000
TOWER_SCENE = "res://assets/models/facilities/deterrent_pylon/tower/deterrent_pylon_tower.tscn"
TOWER_GLB = REPO / "assets" / "models" / "facilities" / SLUG / "tower" / "deterrent_pylon_tower.glb"
TOWER_FIT = 250.0                # how far (mm) the baked tower's bounds may differ from the massing's
TOL = 30.0                       # mm: contact and height tolerance

# The look. Everything below is parameters in millimetres.
CHAMFER_PLINTH, CHAMFER_FIN, CHAMFER_COLUMN = 300.0, 250.0, 300.0     # the column's vertical edges are chamfered
RIB_W, RIB_OUT, RIB_TOP = 100.0, 100.0, 13300.0                      # ribs along the column, to RIB_TOP
RIBS_SOUTH = (-1250.0, 0.0, 1250.0)       # between and beside the hatches (frames end at 1150)
RIBS_SIDE = (-1000.0, 1000.0)             # on the north, west and east faces, clear of the fins (half width 500)
COLLAR_SIDES, COLLAR_R = 16, 2400.0       # the lamp collar: a 16-gon, one flat per lamp
LAMP_COUNT = 16
LAMP_BEZEL_R, LAMP_R = 230.0, 150.0       # corner radii of the bezel and the lamp
LAMP_BEZEL_Z = (-40.0, 30.0)              # the bezel's depth about the mount point (mm along the lamp's +Z)
LAMP_Z = (-40.0, 90.0)                    # the lamp's depth
DRUM_SIDES, DRUM_CHAMFER = 12, 200.0
XDUCER_ROWS, XDUCER_R, XDUCER_OUT = (14100.0, 14900.0), 230.0, 80.0  # transducers on the drum: row heights, radius, relief
MAST_R = 250.0
HATCH_W, HATCH_H, HATCH_OUT = 900.0, 700.0, 150.0                    # the frame
DOOR_W, DOOR_Y, DOOR_OUT = 700.0, (2350.0, 2750.0), 90.0              # the door on the frame (y from-to)
BAR_Y, BAR_OUT = (2780.0, 2880.0), 60.0                              # the lamp bar above the door
BOLT_R, BOLT_OUT = 40.0, 25.0
SINK = 20.0                                # a part on a face sinks this far into it (no gap, no coplanar back)


def box_mm(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float) -> bd.Part:
    """A box from its two corners (mm), no centring."""
    b = bd.Box(x1 - x0, y1 - y0, z1 - z0, align=(bd.Align.MIN, bd.Align.MIN, bd.Align.MIN))
    return b.moved(bd.Location((x0, y0, z0)))


def top_chamfer(shape: bd.Part, mm: float) -> bd.Part:
    return bd.chamfer(shape.faces().sort_by(bd.Axis.Y)[-1].edges(), mm)


def upright(sides: int, r: float, y0: float, h: float, chamfer_top: float = 0.0) -> bd.Part:
    """A polygonal column standing from y0 (flats toward +X, +Z and the others at whole steps)."""
    return at(prism(sides, r, h, chamfer_top), y=y0, rx=-90)


def radial(shape: bd.Shape, deg: float, radius: float, y: float) -> bd.Shape:
    """A part modelled along +Z, moved to `radius` out from the axis in direction `deg` (about Y, 0 = +Z), at height y."""
    a = math.radians(deg)
    return at(shape, x=radius * math.sin(a), y=y, z=radius * math.cos(a), ry=deg)


def apothem(sides: int, r: float) -> float:
    return r * math.cos(math.pi / sides)


def touches(a: bd.Shape, b: bd.Shape, tol: float = 1.0) -> bool:
    return a.distance_to(b) <= tol


def lamp_solids() -> list[Solid]:
    """One lamp in its own frame: the mount point at the origin on the collar's face, +Z outward."""
    bezel = at(prism(8, LAMP_BEZEL_R, LAMP_BEZEL_Z[1] - LAMP_BEZEL_Z[0]), z=LAMP_BEZEL_Z[0])
    lamp = at(prism(8, LAMP_R, LAMP_Z[1] - LAMP_Z[0]), z=LAMP_Z[0])
    return [Solid(bezel, "trim_black"), Solid(lamp, "infra_lamp_amber")]


def hatch(cx: float, y_mid: float, z_face: float) -> list[Solid]:
    """A framed service hatch on the south face (z = z_face), centred on x = cx: frame, door, hand wheel, bolts, lamp bar."""
    f0, f1 = z_face - HATCH_OUT, z_face + SINK
    frame = box_mm(cx - HATCH_W / 2, cx + HATCH_W / 2, y_mid - HATCH_H / 2, y_mid + HATCH_H / 2, f0, f1)
    door = box_mm(cx - DOOR_W / 2, cx + DOOR_W / 2, DOOR_Y[0], DOOR_Y[1], f0 - DOOR_OUT, f0 + SINK)
    hub = at(prism(8, 70.0, 50.0), x=cx + 120.0, y=(DOOR_Y[0] + DOOR_Y[1]) / 2, z=f0 - DOOR_OUT - 50.0 + SINK, ry=180)
    handle = box_mm(cx + 120.0 - 130.0, cx + 120.0 + 130.0, (DOOR_Y[0] + DOOR_Y[1]) / 2 - 20.0,
                    (DOOR_Y[0] + DOOR_Y[1]) / 2 + 20.0, f0 - DOOR_OUT - 80.0, f0 - DOOR_OUT - 40.0)
    bar = box_mm(cx - DOOR_W / 2, cx + DOOR_W / 2, BAR_Y[0], BAR_Y[1], f0 - BAR_OUT, f0 + SINK)
    bolts = [at(prism(6, BOLT_R, BOLT_OUT + SINK), x=cx + sx * 400.0, y=y_mid + sy * 310.0, z=f0 + SINK, ry=180)
             for sx in (-1, 1) for sy in (-1, 1)]
    return ([Solid(frame, "infra_metal_light"), Solid(door, "infra_metal"), Solid(hub, "pipe_metal"),
             Solid(handle, "pipe_metal"), Solid(bar, "infra_lamp_amber")] + [Solid(b, "pipe_metal") for b in bolts])


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    st = site.load(PROGRAM)
    failed, _ = site.check(st)
    expect(not failed, f"the site program fails its own checks: {failed}")
    el = {k: v for k, v in st.els.items()}
    mm = lambda v: v * 1000.0
    sp = {s["id"]: s for s in st.p["service_points"]}
    lo_band, hi_band = st.c["service_height_m"]

    pl, col, lam, emi, rec = el["plinth"], el["column"], el["lamp_ring"], el["emitter"], el["receiver"]
    px0, px1, pz0, pz1 = (mm(v) for v in pl.box)
    cx0, cx1, cz0, cz1 = (mm(v) for v in col.box)
    y_plinth, y_col0, y_col1 = mm(pl.top), mm(col.base), mm(col.top)

    # --- structure ---
    plinth = top_chamfer(box_mm(px0, px1, 0.0, y_plinth, pz0, pz1), CHAMFER_PLINTH)
    column = bd.chamfer(box_mm(cx0, cx1, y_col0, y_col1, cz0, cz1).edges().filter_by(bd.Axis.Y), CHAMFER_COLUMN)
    fins: dict[str, bd.Part] = {}
    for fid in ("buttress_n", "buttress_w", "buttress_e"):
        b = el[fid]
        x0, x1, z0, z1 = (mm(v) for v in b.box)
        fins[fid] = top_chamfer(box_mm(x0, x1, mm(b.base), mm(b.top), z0, z1), CHAMFER_FIN)

    ribs: list[bd.Part] = []
    for x in RIBS_SOUTH:
        ribs.append(box_mm(x - RIB_W / 2, x + RIB_W / 2, y_col0, RIB_TOP, cz0 - RIB_OUT, cz0 + SINK))
    for x in RIBS_SIDE:
        ribs.append(box_mm(x - RIB_W / 2, x + RIB_W / 2, y_col0, RIB_TOP, cz1 - SINK, cz1 + RIB_OUT))
        ribs.append(box_mm(cx1 - SINK, cx1 + RIB_OUT, y_col0, RIB_TOP, x - RIB_W / 2, x + RIB_W / 2))
        ribs.append(box_mm(cx0 - RIB_OUT, cx0 + SINK, y_col0, RIB_TOP, x - RIB_W / 2, x + RIB_W / 2))

    ring_y0, ring_y1 = mm(lam.base), mm(lam.top)
    collar = upright(COLLAR_SIDES, COLLAR_R, ring_y0, ring_y1 - ring_y0, chamfer_top=100.0)
    lamp_y = (ring_y0 + ring_y1) / 2
    lamp_at = COLLAR_R - 10.0            # the baked collar is round (radius COLLAR_R): the bezels sink 50 mm into it

    drum_r = mm(emi.r)
    e0, e1 = mm(emi.base), mm(emi.top)
    drum = upright(DRUM_SIDES, drum_r, e0, e1 - e0, DRUM_CHAMFER)
    drum_at = apothem(DRUM_SIDES, drum_r)
    xducers: list[bd.Shape] = []
    for row, y in enumerate(XDUCER_ROWS):
        for k in range(DRUM_SIDES):
            deg = k * 360.0 / DRUM_SIDES + (360.0 / DRUM_SIDES / 2 if row else 0.0)
            xducers.append(radial(prism(8, XDUCER_R, XDUCER_OUT + SINK), deg, drum_at - SINK, y))
    m0, m1 = mm(rec.base), mm(rec.top)
    mast = upright(8, MAST_R, m0, m1 - m0)

    hatches: dict[str, list[Solid]] = {}
    for sid, s in sp.items():
        hatches[sid] = hatch(mm(s["at"][0]), mm(s["y"]), mm(s["at"][1]))

    lamp = lamp_solids()
    lamp_shapes = [radial(lamp[0].shape, 360.0 * k / LAMP_COUNT, lamp_at, lamp_y) for k in range(LAMP_COUNT)]   # bezels
    everything = ([plinth, column, collar, drum, mast] + list(fins.values()) + ribs + xducers
                  + [s.shape for h in hatches.values() for s in h] + lamp_shapes)

    # --- expects: every geometric constraint of the brief ---
    lo = lambda s: bbox_mm(s)[0]
    hi = lambda s: bbox_mm(s)[1]
    # the plinth and the column stand on the pad
    facility_checks.expect_grounded(plinth, "plinth")
    facility_checks.expect_grounded(plinth.fuse(column), "plinth and column")
    expect(abs(lo(column)[1] - y_plinth) <= TOL and touches(plinth, column), "the column stands on the plinth")
    expect(abs(hi(column)[1] - y_col1) <= TOL, f"the column is {hi(column)[1] / 1000:.1f} m tall to its top; the program says {y_col1 / 1000:.1f} m")
    expect(abs(hi(column)[0] - cx1) <= TOL and abs(lo(column)[2] - cz0) <= TOL, "the column's footprint is the program's")
    # each buttress touches the column and the plinth, and its footprint and height are the program's
    for fid, fin in fins.items():
        b = el[fid]
        x0, x1, z0, z1 = (mm(v) for v in b.box)
        expect(touches(fin, column), f"{fid} does not touch the column")
        expect(touches(fin, plinth), f"{fid} does not stand on the plinth")
        expect(abs(lo(fin)[0] - x0) <= TOL and abs(hi(fin)[0] - x1) <= TOL and abs(lo(fin)[2] - z0) <= TOL
               and abs(hi(fin)[2] - z1) <= TOL and abs(hi(fin)[1] - mm(b.top)) <= TOL, f"{fid} is not the program's box")
    expect(all(lo(f)[1] >= y_plinth - TOL for f in fins.values()), "the fins start at the plinth's top")
    expect(lo(fins["buttress_n"])[2] > 0.0 and hi(fins["buttress_w"])[0] < 0.0 and lo(fins["buttress_e"])[0] > 0.0
           and all(lo(f)[2] > -600.0 for f in fins.values()), "the fins are north, west and east: the front, toward -z, is clear")
    # nothing overhangs: every solid is inside the pad's footprint and every raised one rests on something under it
    for s in everything:
        a, b = lo(s), hi(s)
        expect(a[0] >= px0 - TOL and b[0] <= px1 + TOL and a[2] >= pz0 - TOL and b[2] <= pz1 + TOL, "a part leaves the plinth's footprint")
    parts_by_name = {"plinth": plinth, "column": column, "collar": collar, "drum": drum, "mast": mast, **fins}
    for name, s in parts_by_name.items():
        if name == "plinth":
            continue
        below = [o for n, o in parts_by_name.items() if n != name and lo(o)[1] < lo(s)[1] + TOL]
        expect(any(touches(s, o) for o in below) if lo(s)[1] > TOL else True, f"{name} overhangs: nothing under it holds it")
    for i, r in enumerate(ribs):
        expect(touches(r, column), f"rib {i} does not touch the column")
    for i, x in enumerate(xducers):
        expect(touches(x, drum), f"transducer {i} does not touch the drum")
    # the hatches sit on the column's south face, in the service band above where a diver hangs
    for sid, parts in hatches.items():
        s = sp[sid]
        frame, door, bar = parts[0].shape, parts[1].shape, parts[4].shape
        centre = (lo(frame)[1] + hi(frame)[1]) / 2
        hang = mm(s["stand_y"])
        expect(lo_band * 1000 <= centre - hang <= hi_band * 1000,
               f"{sid}: hatch centre is {(centre - hang) / 1000:.2f} m above where a diver hangs; the band is {lo_band}-{hi_band} m")
        expect(abs((lo(frame)[0] + hi(frame)[0]) / 2 - mm(s["at"][0])) <= TOL, f"{sid}: hatch is not at the service point's x")
        expect(abs(hi(frame)[2] - cz0) <= 2 * SINK and lo(frame)[2] < cz0 - 40.0, f"{sid}: hatch frame is not on the south face")
        expect(touches(frame, column), f"{sid}: hatch frame does not touch the column")
        expect(lo(frame)[0] >= -(cx1 - CHAMFER_COLUMN) and hi(frame)[0] <= cx1 - CHAMFER_COLUMN, f"{sid}: hatch frame runs onto the column's chamfer")
        expect(touches(door, frame) and touches(bar, frame), f"{sid}: door and lamp bar sit on the frame")
        expect(hi(bar)[1] <= hi(frame)[1] and lo(bar)[1] >= hi(door)[1], f"{sid}: lamp bar lies on the frame above the door")
        for other, o in hatches.items():
            if other != sid:
                expect(hi(frame)[0] < lo(o[0].shape)[0] or lo(frame)[0] > hi(o[0].shape)[0], f"hatches {sid} and {other} overlap")
    # the emitter and the lamp ring lie within the program's heights; the lamps sit on a collar
    expect(abs(lo(drum)[1] - e0) <= TOL and abs(hi(drum)[1] - e1) <= TOL, f"the emitter drum spans y {lo(drum)[1]:.0f}..{hi(drum)[1]:.0f}, the program says {e0:.0f}..{e1:.0f}")
    expect(abs(max(hi(x)[1] for x in xducers) - e1) <= e1 - e0 and min(lo(x)[1] for x in xducers) >= e0 - TOL, "transducers lie on the drum")
    expect(abs(lo(collar)[1] - ring_y0) <= TOL and abs(hi(collar)[1] - ring_y1) <= TOL, "the collar spans the program's lamp-ring height")
    expect(abs(lamp_at + (LAMP_Z[1] / 2) - mm(lam.r)) <= 300.0, f"the lamp ring's radius ({lamp_at:.0f} mm) is not the program's {mm(lam.r):.0f} mm")
    for k, s in enumerate(lamp_shapes):
        expect(lo(s)[1] >= ring_y0 - TOL and hi(s)[1] <= ring_y1 + TOL, f"lamp {k} lies outside the ring's height {ring_y0:.0f}..{ring_y1:.0f}")
        expect(touches(s, collar), f"lamp {k} is not mounted on the collar")
    expect(LAMP_COUNT >= 12, "the lamp ring has at least 12 lamps")
    gap = min(lamp_shapes[0].distance_to(o) for o in lamp_shapes[1:])
    expect(gap >= 150.0, f"neighbouring lamps are {gap:.0f} mm apart: they read as one band")
    # the mast stands on the emitter
    expect(abs(lo(mast)[1] - e1) <= TOL and touches(mast, drum), "the mast does not stand on the emitter")
    expect(abs((lo(mast)[0] + hi(mast)[0]) / 2) < 1 and hi(mast)[0] < drum_r, "the mast is on the drum's axis, within its top")
    expect(abs(hi(mast)[1] - m1) <= TOL, f"the mast tops out at {hi(mast)[1]:.0f} mm; the program says {m1:.0f} mm")

    # --- write ---
    # the baked tower stands where its massing does, within TOWER_FIT (it goes below the seabed; the massing stops at it)
    built = read_glb(TOWER_GLB)
    boxes = [bbox_mm(s) for s in everything if s not in lamp_shapes]
    for ax, name in enumerate("xyz"):
        m0_, m1_ = min(b[0][ax] for b in boxes), max(b[1][ax] for b in boxes)
        b0, b1 = built["bounds"][0][ax] * 1000.0, built["bounds"][1][ax] * 1000.0
        lo_ok = b0 <= m0_ + TOWER_FIT if ax == 1 else abs(b0 - m0_) <= TOWER_FIT
        expect(lo_ok and abs(b1 - m1_) <= TOWER_FIT,
               f"the baked tower spans {b0:.0f}..{b1:.0f} mm in {name}; its massing spans {m0_:.0f}..{m1_:.0f}: "
               "rebuild it (structure.py build deterrent_pylon_tower)")
    tower_tris = sum(built["surfaces"].values())
    lrep = export_solids_glb(lamp, d / f"{SLUG}_lamp.glb", "PylonLamp")
    tris = tower_tris + LAMP_COUNT * lrep["triangles"]
    expect(tris <= TRIANGLE_BUDGET, f"{tris} triangles; the budget for facilities is {TRIANGLE_BUDGET}")

    s = Scene("DeterrentPylon", script=None)
    s.node("Structure", instance=TOWER_SCENE)
    s.node("CellBay", type_="Marker3D", props={"transform": Xform(origin=(*sp["cell_bay"]["at"][:1], sp["cell_bay"]["y"], sp["cell_bay"]["at"][1]))})
    s.node("ArmPanel", type_="Marker3D", props={"transform": Xform(origin=(*sp["arm_panel"]["at"][:1], sp["arm_panel"]["y"], sp["arm_panel"]["at"][1]))})
    s.node("Emitter", type_="Marker3D", props={"transform": Xform(origin=(emi.at[0], (emi.base + emi.top) / 2, emi.at[1]))})
    ring = s.node("LampRing", type_="Marker3D", props={"transform": Xform(origin=(lam.at[0], lamp_y / 1000, lam.at[1]))})
    for k in range(LAMP_COUNT):
        deg = 360.0 * k / LAMP_COUNT
        a = math.radians(deg)
        s.node(f"Lamp{k:02d}", parent=ring, instance=lrep["glb"],
               props={"transform": Xform(basis=rot_y(deg), origin=(lamp_at * math.sin(a) / 1000, 0.0, lamp_at * math.cos(a) / 1000))})
    s.node("NetworkControl", type_="Marker3D", props={"transform": Xform(origin=(col.centre()[0], (col.base + col.top) / 2, col.centre()[1]))})
    s.write(d / f"{SLUG}.tscn")
    _cameras(d, st)

    write_entry(GROUP, SLUG, {
        "kind": "facility",
        "summary": "Deterrent pylon (#927), an unmanned site: buttressed plinth, ribbed 12 m column with three fins (n, w, e; the front "
                   "toward -z is clear), a collar with 16 separate amber lamps (Lamp00..Lamp15 under LampRing), the emitter drum of "
                   "transducers, the receiver mast, and two framed service hatches with lamp bars on the south face. Static: no "
                   "script. Anchors: CellBay, ArmPanel, Emitter, LampRing, NetworkControl.",
        "tags": ["facility", "unmanned", "infrastructure", "deterrent pylon", "emitter", "lamp ring", "service hatch", "static"],
        "scene": res(d / f"{SLUG}.tscn"),
        "program": "assets/models/facilities/deterrent_pylon/program.yaml",
        "mount": "site frame: seabed at Y=0, column on the origin, the front (hatches, approach) toward -Z; needs the flat pad `cadkit site` reports",
        "footprint_mm": [px1 - px0, pz1 - pz0],
        "height_mm": round(hi(mast)[1], 1),
        "anchors": {"CellBay": "the cell bay's service point", "ArmPanel": "the arming panel's service point",
                    "Emitter": "the centre of the emitter drum", "LampRing": "the ring's centre; its children are Lamp00..Lamp15",
                    "NetworkControl": "the column's centre"},
        "uses": [],
        "triangles": tris,
        "triangle_budget": TRIANGLE_BUDGET,
        "triangles_by_part": {"structure": tower_tris, "lamp (x16)": lrep["triangles"]},
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d: Path, st: "site.Site") -> None:
    """Review cameras under sea light: the program's greybox cameras (the concept images' viewpoints), plus two the look needs."""
    cams = []
    for c in st.p["cameras"]:
        # a Blender lens in mm on a 36 mm sensor is a horizontal field of view; the shot scene takes a vertical one (16:10)
        h = 2 * math.atan(18.0 / c["lens"])
        v = 2 * math.atan(math.tan(h / 2) / 1.6)
        cams.append({"name": c["id"], "pos": c["pos"], "look_at": c["look"], "fov": round(math.degrees(v), 1), "light": "sea"})
    cams += [
        {"name": "silhouette_100m", "pos": [0.0, 4.0, -100.0], "look_at": [0.0, 9.0, 0.0], "fov": 24.0, "light": "sea"},
        {"name": "lamps_close", "pos": [0.0, 11.3, -9.0], "look_at": [0.0, 11.5, 0.0], "fov": 40.0, "light": "sea"},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
