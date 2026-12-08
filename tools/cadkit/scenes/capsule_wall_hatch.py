"""capsule_wall_hatch: a capsule hinged wall hatch (a panel). Brief: assets/models/panels/capsule_wall_hatch/brief.yaml (concept #2005).

An upright capsule opening, 0.60 x 1.20 m clear, in a heavy grey collar standing 70 mm out of the bulkhead face (Z=0, centred
on the opening, the operator on +Z). A matching leaf is hung on two side hinges and swings away from the operator into the
room (-Z). The leaf is its own GLB with its hinge axis through its origin; the root is a `HingedHatch`, whose `lever` is the
orange `prime_lever` on the leaf's face. An orange grab handle on the leaf also works it. A green lamp (shut) and a red strip
(open) sit on a plate beside the frame.

One script, two scenes: `capsule_wall_hatch_left` (hinges on the operator's left, X < 0; `hinge_side` = 1) and
`capsule_wall_hatch_right` (the mirror; `hinge_side` = -1). The frame and the leaf are mirrored per scene.

The leaf shuts 12 mm behind the face (a raised rim meets the seal ring at Z=0) so that, hinged about its front plane, it swings
clear of the collar: nothing of the leaf body is ever in front of Z=0, and at 100 degrees it lies wholly outside the opening.

Frame (mm): X right, Y up, origin at the opening's centre, Z out of the wall toward the operator. Leaf frame: its hinge axis
(a line along Y) through the origin; the leaf extends along `free` (+X for a left hinge, -X for a right one).
"""
import json

import numpy as np
import build123d as bd

from cadkit import mount
from cadkit.solids import Solid, at, bbox_mm, box, expect, expect_in_front, export_solids_glb, prism
from cadkit.library import entry, note, out_dir, quiet_noise, res, scene_path, write_entry
from cadkit.tscn import NodePath, Scene, Xform, grab_box

SLUG, GROUP = "capsule_wall_hatch", "panels"
USES: list[str] = ["prime_lever", "indicator_lamp", "led_strip_alarm"]
# M13.32: the baked route (docs/asset_process.md 8.2). The cap is for the whole scene (frame + leaf + the instanced parts), so the
# 20,000 target is shared: each of the two GLBs gets half of it.
BAKE = {"target_triangles": 10000, "cap": 30000, "fillet_mm": 3}
TRIANGLE_BUDGET = BAKE["cap"]
SIDES = {"left": -1, "right": 1}                 # the hinge's side of the opening (sign of X)

# The brief's constraints.
OPEN_W, OPEN_H = 600.0, 1200.0                   # clear opening
SILL_MM = 250.0                                  # the opening's bottom above the deck
MIN_OPEN_DEG = 95.0
OPEN_DEG = 100.0
EYE = np.array([0.0, 350.0, 500.0])              # operator_eye_m
SHOULDER = EYE - np.array([0.0, 250.0, 0.0])
REACH = 1100.0
MAX_INTRUSION = 250.0                            # the lever and handle, open, may reach this far into the opening

# The frame (a collar on the wall).
FRAME_W, FRAME_H, FRAME_D = 760.0, 1360.0, 70.0
SEAL_W, SEAL_H, SEAL_T = 620.0, 1220.0, 10.0     # the seal ring: inner edge is the clear opening
HOLE_W, HOLE_H = SEAL_W, SEAL_H                  # the collar's hole; the seal ring narrows it to the opening
CHAMFER = 6.0

# The leaf.
LEAF_W, LEAF_H, LEAF_T = 640.0, 1240.0, 50.0
LEAF_GAP = 12.0                                  # the leaf's front plane sits this far behind the face; its rim meets the seal
HINGE_X = OPEN_W / 2 + 20.0                      # the axis, from the opening's centre: 20 mm beyond the opening's edge
PLATE_W, PLATE_H, PLATE_T = 560.0, 1120.0, 8.0   # the raised face plate on the leaf
RIM_W, RIM_H = 620.0, 1220.0                     # the rim, same ring as the seal, meets it at Z=0
BARREL_R, BARREL_H = 11.0, 90.0
BARREL_YS = (-220.0, 220.0)

# Controls on the leaf, leaf-local: x is measured along the free direction from the axis.
LEVER_X, LEVER_Y = 200.0, 330.0
HANDLE_X, HANDLE_Y0, HANDLE_Y1, HANDLE_OUT, HANDLE_R = 440.0, -180.0, 80.0, 70.0, 13.0

# The lamp plate, beside the frame on the free side.
PLATE2_X0, PLATE2_X1, PLATE2_H, PLATE2_Y, PLATE2_T = FRAME_W / 2, FRAME_W / 2 + 130.0, 260.0, 255.0, 16.0
LAMP_X, LAMP_SCALE = (PLATE2_X0 + PLATE2_X1) / 2, 2.0
LAMPS = [("ClosedLamp", "indicator_lamp", 330.0, LAMP_SCALE), ("OpenLamp", "led_strip_alarm", 180.0, 1.5)]


def stadium(w: float, h: float, d: float) -> bd.Part:
    """An upright capsule w wide by h tall, centred in X and Y, from Z=0 to d."""
    with bd.BuildPart() as b:
        with bd.BuildSketch():
            bd.SlotOverall(h, w, rotation=90)
        bd.extrude(amount=d)
    return b.part


def ring(w_out: float, h_out: float, w_in: float, h_in: float, d: float, chamfer: float = 0.0) -> bd.Shape:
    r = stadium(w_out, h_out, d) - stadium(w_in, h_in, d)
    if chamfer > 0:
        r = bd.chamfer(r.faces().sort_by(bd.Axis.Z)[-1].outer_wire().edges(), chamfer)
    return r


def _along_y(r: float, y0: float, y1: float, x: float, z: float, sides: int = 8) -> bd.Shape:
    return at(prism(sides, r, y1 - y0), rx=-90, x=x, y=y0, z=z)


def _along_z(r: float, z0: float, z1: float, x: float, y: float, sides: int = 8) -> bd.Shape:
    return at(prism(sides, r, z1 - z0), x=x, y=y, z=z0)


def frame_solids(side: str) -> list[Solid]:
    """The static frame, in the scene's frame. Everything is in front of Z=0."""
    f = -SIDES[side]                                       # +1 toward the free side (the lamp plate's side)
    collar = ring(FRAME_W, FRAME_H, HOLE_W, HOLE_H, FRAME_D, CHAMFER)
    seal = ring(SEAL_W, SEAL_H, OPEN_W, OPEN_H, SEAL_T)
    plate = at(box(PLATE2_X1 - PLATE2_X0, PLATE2_H, PLATE2_T * 2, chamfer_mm=2.0), f * (PLATE2_X0 + PLATE2_X1) / 2, PLATE2_Y)
    straps = [at(box(70.0, 100.0, 8.0, chamfer_mm=2.0), -f * 345.0, y, FRAME_D) for y in BARREL_YS]
    hx = FRAME_W / 2 - 35.0
    bolts = [(f * s * hx, 0.0) for s in (1, -1)]
    cap = hx
    bolts += [(0.0, s * (OPEN_H / 2 + (FRAME_H - OPEN_H) / 4 + 0.0)) for s in (1, -1)]
    cy = (FRAME_H - FRAME_W) / 2                           # the cap circles' centre height
    for s in (1, -1):
        for a in (45.0, 135.0):
            bolts.append((cap * np.cos(np.radians(a)), s * (cy + cap * np.sin(np.radians(a)))))
    for s in (1, -1):                                      # the top and bottom bolts sit on the cap circle
        bolts[2 if s == 1 else 3] = (0.0, s * (cy + cap))
    strap_bolts = [(-f * 345.0, y + dy) for y in BARREL_YS for dy in (-32.0, 32.0)]
    hex_ = [at(prism(6, 9.0, 5.0), x, y, FRAME_D) for x, y in bolts] + \
           [at(prism(6, 7.0, 4.0), x, y, FRAME_D + 8.0) for x, y in strap_bolts]
    return ([Solid(collar, "hull_metal"), Solid(seal, "trim_black"), Solid(plate, "interior_dark")]
            + [Solid(s, "hull_metal") for s in straps] + [Solid(b, "trim_black") for b in hex_])


def leaf_body_solids(side: str) -> list[Solid]:
    """The leaf's body, in the leaf's frame: the hinge axis along Y through the origin, the front plane at Z=0."""
    f = -SIDES[side]
    cx = f * LEAF_W / 2
    slab = at(stadium(LEAF_W, LEAF_H, LEAF_T), cx, 0.0, -LEAF_T)
    slab = bd.chamfer(slab.faces().sort_by(bd.Axis.Z)[0].edges(), 4.0)
    face = at(stadium(PLATE_W, PLATE_H, PLATE_T), cx, 0.0, 0.0)
    rim = at(ring(RIM_W, RIM_H, OPEN_W, OPEN_H, LEAF_GAP), cx, 0.0, 0.0)
    barrels = [_along_y(BARREL_R, y - BARREL_H / 2, y + BARREL_H / 2, 0.0, 0.0, 12) for y in BARREL_YS]
    return [Solid(slab, "hull_metal"), Solid(face, "interior_panel"), Solid(rim, "trim_black")] + [Solid(b, "hull_metal") for b in barrels]


def handle_solids(side: str) -> list[Solid]:
    f = -SIDES[side]
    x = f * HANDLE_X
    z0, z1 = PLATE_T, PLATE_T + HANDLE_OUT
    bar = _along_y(HANDLE_R, HANDLE_Y0, HANDLE_Y1, x, z1)
    posts = [_along_z(HANDLE_R, z0, z1 + HANDLE_R, x, y) for y in (HANDLE_Y0 + HANDLE_R, HANDLE_Y1 - HANDLE_R)]
    return [Solid(s, "control_interface") for s in (bar, *posts)]


def _depth(slug: str) -> tuple[float, float]:
    e = entry(slug)
    d = e.get("depth_mm")
    return (d["behind_origin"], d["in_front_of_origin"]) if d else (0.0, e["stand_out_mm"])


def placements(side: str) -> dict:
    """The instanced scenes: the lever on the leaf (leaf frame) and the two lamps on the lamp plate (scene frame)."""
    f = -SIDES[side]
    behind, front = _depth("prime_lever")
    lever = {"name": "PrimeLever", "slug": "prime_lever", "x": f * LEVER_X, "y": LEVER_Y, "host": PLATE_T,
             "z": PLATE_T + mount.stand_off(behind), "front": front}
    lever["offset"] = lever["z"] - lever["host"]
    lamps = []
    for name, slug, y, sc in LAMPS:
        b, fr = _depth(slug)
        z = PLATE2_T * 2 + mount.stand_off(b * sc)
        lamps.append({"name": name, "slug": slug, "x": f * LAMP_X, "y": y, "scale": sc, "host": PLATE2_T * 2, "z": z,
                      "offset": z - PLATE2_T * 2, "front": z + fr * sc})
    return {"lever": lever, "lamps": lamps}


def _inside(shapes, p) -> bool:
    v = bd.Vector(*p)
    return any(s.is_inside(v) for s in shapes)


def _clear_extent(shapes, axis: int, fixed: list[float], limit: float) -> float:
    """The width of the clear gap round the origin along `axis`: walk out each way to the first solid, then bisect to its face."""
    out = []
    for sgn in (1.0, -1.0):
        lo, hi = 0.0, None
        for k in range(1, int(limit) + 1):
            p = list(fixed)
            p[axis] = sgn * k
            if _inside(shapes, p):
                hi = float(k)
                break
            lo = float(k)
        expect(hi is not None, f"no solid within {limit:.0f} mm of the centre along axis {axis}")
        for _ in range(10):
            mid = (lo + hi) / 2
            p = list(fixed)
            p[axis] = sgn * mid
            lo, hi = (lo, mid) if _inside(shapes, p) else (mid, hi)
        out.append(lo)
    return out[0] + out[1]


def _seg_clear(shapes, a, b, stop_mm: float = 4.0, step_mm: float = 2.0) -> bool:
    a, b = np.array(a, float), np.array(b, float)
    length = float(np.linalg.norm(b - a))
    n = max(2, int((length - stop_mm) / step_mm))
    for k in range(n):
        if _inside(shapes, a + (b - a) * (k * step_mm / length)):
            return False
    return True


def _leaf_to_scene(side: str, p) -> np.ndarray:
    return np.array([SIDES[side] * (OPEN_W / 2 + 20.0) + p[0], p[1], -LEAF_GAP + p[2]])


def checks(side: str, frame: list[Solid], leaf: list[Solid], handle: list[Solid], pl: dict) -> dict:
    h = SIDES[side]
    f = -h
    hx, zh = h * HINGE_X, -LEAF_GAP
    # Solids, in the scene's frame, closed.
    leaf_scene = [at(s.shape, hx, 0.0, zh) for s in leaf]
    handle_scene = [at(s.shape, hx, 0.0, zh) for s in handle]
    fshapes = [s.shape for s in frame]
    expect_in_front(frame, SLUG)
    # The clear opening, probed on the solid: its narrowest through the depth of the collar.
    probes = [(zq, _clear_extent(fshapes, 0, [0.0, 0.0, zq], 500.0), _clear_extent(fshapes, 1, [0.0, 0.0, zq], 700.0))
              for zq in (1.0, 5.0, 30.0, 65.0)]
    w = min(p[1] for p in probes)
    ht = min(p[2] for p in probes)
    expect(abs(w - OPEN_W) <= 1.0 and abs(ht - OPEN_H) <= 1.0, f"clear opening {w:.1f} x {ht:.1f} mm; the brief says {OPEN_W:.0f} x {OPEN_H:.0f}")
    # The opening's bottom is the sill height above the deck: the deck is at Y = -(OPEN_H / 2 + SILL).
    deck_y = -(OPEN_H / 2 + SILL_MM)
    # Travel and the open leaf.
    expect(OPEN_DEG >= MIN_OPEN_DEG, f"leaf travel {OPEN_DEG:.0f} degrees; at least {MIN_OPEN_DEG:.0f}")
    axis = bd.Axis((hx, 0.0, zh), (0.0, 1.0, 0.0))
    swept_min_z, front_z = 0.0, 0.0
    for deg in np.arange(0.0, OPEN_DEG + 0.01, 2.5):
        for s in leaf_scene:
            r = s.rotate(axis, -h * deg)
            lo, hi = bbox_mm(r)
            expect(hi[2] <= 0.01, f"leaf body reaches {hi[2]:.2f} mm in front of the face at {deg:.1f} degrees: it would meet the collar")
            swept_min_z = min(swept_min_z, lo[2])
    ang = -h * OPEN_DEG
    open_body = [s.rotate(axis, ang) for s in leaf_scene]
    xs_lo = min(bbox_mm(s)[0][0] for s in open_body)
    xs_hi = max(bbox_mm(s)[1][0] for s in open_body)
    clear = xs_hi <= -OPEN_W / 2 + 0.01 if h < 0 else xs_lo >= OPEN_W / 2 - 0.01
    expect(clear, f"open at {OPEN_DEG:.0f} degrees the leaf body spans X {xs_lo:.1f}..{xs_hi:.1f}; it must lie outside the opening (|X| >= {OPEN_W / 2:.0f})")
    # Handle and lever, open: how far each reaches into the opening.
    open_handle = [s.rotate(axis, ang) for s in handle_scene]
    lev = pl["lever"]
    lever_box = [_leaf_to_scene(side, (lev["x"] + sx * 42.0, lev["y"] + sy * 165.0, zz))
                 for sx in (-1, 1) for sy in (-1, 1) for zz in (lev["z"], lev["z"] + lev["front"])]
    pts = [_rot_y(q, np.array([hx, zh]), ang) for q in lever_box]
    hand_pts = [np.array([bbox_mm(s)[k][0], 0, bbox_mm(s)[k][2]]) for s in open_handle for k in (0, 1)]
    hand_x = [p[0] for p in hand_pts]
    lever_x = [p[0] for p in pts]
    if h < 0:
        reach_in = max(max(lever_x), max(hand_x)) + OPEN_W / 2
    else:
        reach_in = OPEN_W / 2 - min(min(lever_x), min(hand_x))
    reach_in = max(reach_in, 0.0)
    expect(reach_in <= MAX_INTRUSION, f"open, the lever and handle reach {reach_in:.0f} mm into the opening; at most {MAX_INTRUSION:.0f}")
    # Reach: the lever (both ends of its throw), the handle and both lamps, from the shoulder.
    lever_e = entry("prime_lever")
    pts_reach = {}
    for end, key in (("lever_up", "up_yz"), ("lever_down", "down_yz")):
        ty, tz = lever_e["handle_tip_mm"][key]
        pts_reach[end] = _leaf_to_scene(side, (lev["x"], lev["y"] + ty, lev["z"] + tz))
    pts_reach["lever_pivot"] = _leaf_to_scene(side, (lev["x"], lev["y"], lev["z"]))
    hz = PLATE_T + HANDLE_OUT
    for name, y in (("handle_top", HANDLE_Y1), ("handle_mid", (HANDLE_Y0 + HANDLE_Y1) / 2), ("handle_bottom", HANDLE_Y0)):
        pts_reach[name] = _leaf_to_scene(side, (f * HANDLE_X, y, hz))
    for lp in pl["lamps"]:
        pts_reach[lp["name"]] = np.array([lp["x"], lp["y"], lp["z"]])
    reach = {k: round(float(np.linalg.norm(p - SHOULDER)), 1) for k, p in pts_reach.items()}
    for k, d in reach.items():
        expect(d <= REACH, f"{k} is {d:.0f} mm from the shoulder; reach is {REACH:.0f}")
    # Sight lines from the eye to the lever's grip (both ends), the handle and both lamps: nothing static or on the closed leaf in the way.
    blockers = fshapes + [s for s in leaf_scene]
    for k, p in pts_reach.items():
        if k == "lever_pivot":
            continue
        expect(_seg_clear(blockers, EYE, p), f"no line of sight from the operator's eye to {k}")
    # Lamps face the eye within 70 degrees.
    for lp in pl["lamps"]:
        v = EYE - np.array([lp["x"], lp["y"], lp["z"] + 1.0])
        a = float(np.degrees(np.arccos(v[2] / np.linalg.norm(v))))
        expect(a <= 70.0, f"{lp['name']} faces the eye within 70 degrees ({a:.0f})")
    # Mounts: the 2 mm rule for each instanced scene.
    mounts = [mount.record("PrimeLever", "prime_lever", lev["offset"], "leaf face plate")]
    mounts += [mount.record(lp["name"], lp["slug"], lp["offset"], "lamp plate") for lp in pl["lamps"]]
    expect(not mount.problems(SLUG, {"mounts": mounts}, entry), "no instanced face coplanar with its host face")
    # The lever and lamps fit their hosts.
    expect(abs(lev["x"]) + 42.0 <= PLATE_W / 2 + LEAF_W / 2 - 20.0 and lev["y"] + 165.0 <= PLATE_H / 2 - 10.0, "lever inside the leaf's face plate")
    expect(HANDLE_Y1 + HANDLE_R <= PLATE_H / 2 - 10.0 and abs(HANDLE_X - LEVER_X) > 42.0 + 40.0, "handle on the plate, clear of the lever")
    for lp in pl["lamps"]:
        expect(abs(lp["x"]) - 30.0 >= PLATE2_X0 and abs(lp["x"]) + 30.0 <= PLATE2_X1 and abs(lp["y"] - PLATE2_Y) <= PLATE2_H / 2 - 15.0,
               f"{lp['name']} inside the lamp plate")
    # Closed depth: the frame, the handle and the lever's whole sweep.
    closed_front = max(max(bbox_mm(s.shape)[1][2] for s in frame), max(bbox_mm(s)[1][2] for s in handle_scene),
                       zh + lev["z"] + lev["front"] - 0.0)
    swept_lever = min(_rot_y(q, np.array([hx, zh]), -h * deg)[2] for deg in np.arange(0.0, OPEN_DEG + 0.01, 2.5) for q in lever_box)
    behind = -min(swept_min_z, swept_lever)
    lo = [min(bbox_mm(s.shape)[0][i] for s in frame) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in frame) for i in range(3)]
    return {"width_mm": round(hi[0] - lo[0], 1), "height_mm": round(hi[1] - lo[1], 1), "clear_opening_mm": [round(w, 1), round(ht, 1)],
            "closed_front_mm": round(closed_front, 1), "swept_behind_mm": round(behind, 1), "open_deg": OPEN_DEG,
            "intrusion_open_mm": round(reach_in, 1), "reach_mm": reach, "reach_limit_mm": REACH, "deck_y_mm": deck_y,
            "frame_x_mm": [round(lo[0], 1), round(hi[0], 1)], "mounts": mounts, "frame_depth_mm": round(hi[2], 1)}


def _plain(v):
    """Numpy scalars to Python numbers, for the YAML entry."""
    return json.loads(json.dumps(v, default=float))


def _rot_y(p: np.ndarray, axis_xz: np.ndarray, deg: float) -> np.ndarray:
    """Rotate a point about the vertical axis through (axis_xz[0], ., axis_xz[1]) by `deg` degrees (right-handed about +Y)."""
    a = np.radians(deg)
    dx, dz = p[0] - axis_xz[0], p[2] - axis_xz[1]
    return np.array([axis_xz[0] + dx * np.cos(a) + dz * np.sin(a), p[1], axis_xz[1] - dx * np.sin(a) + dz * np.cos(a)])


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sheet_scenes, tris_by, figs_by = {}, {}, {}
    for side in SIDES:
        frame, leaf, handle, pl = frame_solids(side), leaf_body_solids(side), handle_solids(side), placements(side)
        figs = checks(side, frame, leaf, handle, pl)
        h = SIDES[side]
        f = -h
        rf = export_solids_glb(frame, d / f"{SLUG}_{side}_frame.glb", "CapsuleWallHatchFrame", bake=BAKE)
        rl = export_solids_glb(leaf + handle, d / f"{SLUG}_{side}_leaf.glb", "CapsuleWallHatchLeaf", bake=BAKE)
        s = Scene("CapsuleWallHatch", script="res://src/interact/hinged_hatch.gd")
        s.node("Frame", instance=rf["glb"])
        s.node("Leaf", instance=None, props={"transform": Xform(origin=(h * HINGE_X / 1000, 0.0, -LEAF_GAP / 1000))})
        s.node("Body", parent="Leaf", instance=rl["glb"])
        lev = pl["lever"]
        s.node("PrimeLever", parent="Leaf", instance=scene_path("prime_lever"),
               props={"transform": Xform(origin=(lev["x"] / 1000, lev["y"] / 1000, lev["z"] / 1000))})
        s.node("Handle", parent="Leaf")
        grab_box(s, "Leaf/Handle", (0.07, (HANDLE_Y1 - HANDLE_Y0 + 30.0) / 1000, (HANDLE_OUT + 40.0) / 1000),
                 (f * HANDLE_X / 1000, (HANDLE_Y0 + HANDLE_Y1) / 2000, (PLATE_T + HANDLE_OUT / 2) / 1000))
        for lp in pl["lamps"]:
            sc = lp["scale"]
            s.node(lp["name"], instance=scene_path(lp["slug"]),
                   props={"transform": Xform(basis=np.diag([sc, sc, sc]), origin=(lp["x"] / 1000, lp["y"] / 1000, lp["z"] / 1000))})
        s.node("Clank", type_="Node", script="res://src/noise/sound_emitter.gd",
               props={"sound_type": s.ext("Resource", "res://src/noise/sound_types/hatch_clank.tres")})
        s.node("OperatorEye", props={"transform": Xform(origin=tuple(float(v) / 1000 for v in EYE))})
        s.set(".", leaf=NodePath("Leaf"), lever=NodePath("Leaf/PrimeLever"), closed_lamp=NodePath("ClosedLamp"),
              open_lamp=NodePath("OpenLamp"), emitter=NodePath("Clank"), hinge_side=1 if h < 0 else -1, open_angle_deg=OPEN_DEG,
              start_latched=False, label="HATCH", noise_profile=quiet_noise(s))
        s.write(d / f"{SLUG}_{side}.tscn")
        tris = rf["triangles"] + rl["triangles"] + entry("prime_lever")["triangles"] + sum(entry(p["slug"])["triangles"] for p in pl["lamps"])
        expect(tris <= TRIANGLE_BUDGET, f"{side} hatch within the {TRIANGLE_BUDGET:,} triangle budget ({tris})")
        sheet_scenes[side] = res(d / f"{SLUG}_{side}.tscn")
        tris_by[side] = {"frame": rf["triangles"], "leaf": rl["triangles"], "total": tris}
        figs_by[side] = figs
    f0 = figs_by["left"]
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "panel",
        "summary": "Capsule hinged wall hatch: an upright 0.60 x 1.20 m capsule opening in a heavy grey collar, closed by a matching "
                   "leaf on two side hinges that swings away from the operator into the room (-Z, 100 degrees). The leaf carries "
                   "the orange prime lever and an orange grab handle; a green lamp (shut) and a red strip (open) sit on a plate "
                   "beside the frame. Root is HingedHatch. Two scenes, hinge on the operator's left or right.",
        "tags": ["panel", "hatch", "door", "wall hatch", "capsule", "hinged", "bulkhead", "lever", "ladder"],
        "scene": sheet_scenes["left"],
        "variants": sheet_scenes,
        "behaviour": {"script": "HingedHatch", "wire": {
            "root": "HingedHatch: `leaf`=Leaf, `lever`=Leaf/PrimeLever, `closed_lamp`=ClosedLamp, `open_lamp`=OpenLamp, `emitter`=Clank "
                    "(hatch_clank.tres); starts unlatched so one lever pull opens it; gate() is the ladder hand-off",
            "left": "capsule_wall_hatch_left: hinges at X < 0 (the operator's left), hinge_side 1",
            "right": "capsule_wall_hatch_right: hinges at X > 0, hinge_side -1",
            "handle": "Leaf/Handle/Grab (layer 2) is the grab handle: a click throws the hatch once unlatched",
            "eye": "OperatorEye (standing or on the ladder, 0.5 m out, 0.35 m above the opening's centre)"}},
        "footprint_mm": [float(f0["width_mm"]), float(f0["height_mm"])],
        "stand_out_mm": float(f0["closed_front_mm"]),
        "depth_mm": _plain({"behind_origin": f0["swept_behind_mm"], "in_front_of_origin": f0["closed_front_mm"]}),
        "mount": "bulkhead face on Z=0, centred on the opening (X, Y); the room, where the leaf swings, toward -Z",
        "clear_opening_mm": _plain(f0["clear_opening_mm"]),
        "sill_above_deck_mm": SILL_MM,
        "operator_eye_m": [float(v) / 1000 for v in EYE],
        "reach_m": REACH / 1000,
        "mounts": _plain(f0["mounts"]),
        "uses": list(USES),
        "triangles": tris_by["left"]["total"],
        "bake": {"target_triangles": 2 * BAKE["target_triangles"], "cap": BAKE["cap"], "fillet_mm": BAKE["fillet_mm"]},
        "triangles_by_part": tris_by,
        "checks": _plain({k: v for k, v in f0.items() if k != "mounts"}),
    })
    return {"slug": SLUG, "triangles": tris_by["left"]["total"]}


def _cameras(d) -> None:
    eye = [round(float(v) / 1000, 3) for v in EYE]
    cams = [
        {"name": "concept_front_three_quarter", "pos": [1.7, 0.3, 2.6], "look_at": [0.1, 0.0, 0.1], "fov": 45.0},
        {"name": "concept_front", "pos": [0.0, 0.1, 3.0], "look_at": [0.0, 0.0, 0.0], "fov": 40.0},
        {"name": "operator_eye", "pos": eye, "look_at": [0.0, 0.1, 0.0], "fov": 75.0},
        {"name": "operator_eye_red", "pos": eye, "look_at": [0.0, 0.1, 0.0], "fov": 75.0, "light": "red"},
        {"name": "profile_right", "pos": [4.0, 0.0, 0.0], "look_at": [0.0, 0.0, 0.0], "ortho": 1.6},
        {"name": "front", "pos": [0.0, 0.0, 4.0], "look_at": [0.0, 0.0, 0.0], "ortho": 1.6},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
