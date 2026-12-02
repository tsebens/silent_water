"""sliding_wall_hatch: a sliding wall hatch (a panel). Brief: assets/models/panels/sliding_wall_hatch/brief.yaml (concept #2006).

A rounded-rectangle frame on the bulkhead face (Z=0), clear opening 0.61 x 1.11 m, rails above and below, a rubber seal
ring, hex bolts. The leaf is its own GLB and slides along X into a pocket cover standing beside the frame (a hollow
box, 0.665 m of room for the leaf). A latch boss above the frame carries the orange lever latch (a `SwitchLever`
swinging flat against the boss) and the two lamp strips (green shut, red open). The leaf carries an orange grab handle
in a recess. The root is a `SlidingHatch`. Pockets are built for both hands (`PocketRight`, `PocketLeft`, the left one
hidden); handedness is the root's `handedness` plus which pocket is shown, set on the instance.

Frame (mm): X right, Y up, origin at the opening's centre, back on Z=0 (the bulkhead face), operator toward +Z.
The latch lever's node is turned so its pivot axis runs along Z (its local X is world Z, local Z is world -X): the
arm lies flat on the boss and swings in the XY plane; down (the min end) is latched, up (the max end) unlatched.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit import mount
from cadkit.solids import Solid, at, bbox_mm, box, expect, expect_in_front, export_solids_glb, prism
from cadkit.library import entry, note, out_dir, quiet_noise, res, scene_path, write_entry
from cadkit.tscn import NodePath, Scene, Xform, grab_box

SLUG, GROUP = "sliding_wall_hatch", "panels"
USES: list[str] = ["led_strip", "led_strip_alarm"]
TRIANGLE_BUDGET = 4000

# The brief's constraints.
OPEN_MIN_W, OPEN_MIN_H = 600.0, 1100.0
POCKET_MIN = 650.0                              # wall wanted beside the opening for the leaf
EYE = np.array([0.0, 350.0, 500.0])             # operator_eye_m
SHOULDER = EYE - np.array([0.0, 250.0, 0.0])
REACH = 1100.0

# The frame.
OPEN_W, OPEN_H, OPEN_R = 610.0, 1110.0, 40.0    # the hole through the frame
FRAME_W, FRAME_H, FRAME_R, FRAME_D = 770.0, 1290.0, 70.0, 40.0
SEAL_IN, SEAL_W, SEAL_T = 6.0, 22.0, 6.0        # seal ring: gap from the hole edge, width, height off the face
RAIL_Y, RAIL_T, RAIL_D, RAIL_HALF = 620.0, 32.0, 40.0, 340.0
BOLT_R, BOLT_H = 9.0, 5.0

# The leaf (z 47..71), in front of the seal ring and the rails' inner faces.
LEAF_HW, LEAF_HH, LEAF_Z0, LEAF_T = 330.0, 600.0, 47.0, 24.0
LEAF_Z1 = LEAF_Z0 + LEAF_T
LEAF_R = 60.0
RECESS_W, RECESS_H, RECESS_D, RECESS_Y = 70.0, 240.0, 12.0, -60.0
HANDLE_W, HANDLE_H, HANDLE_T = 34.0, 200.0, 8.0
TRAVEL = 635.0

# The pocket covers.
COVER_X0, COVER_X1, COVER_D = 316.0, 990.0, 84.0
CAV_X0, CAV_X1, CAV_HH, CAV_Z0, CAV_Z1 = 300.0, 970.0, 604.0, 44.0, 76.0
COVER_BOLT_Y, COVER_BOLT_XS = 625.0, (400.0, 560.0, 720.0, 880.0, 960.0)

# The latch boss and lever.
BOSS_W, BOSS_H, BOSS_D, BOSS_Y = 300.0, 150.0, 40.0, 715.0
LEVER_X, LEVER_Y, LEVER_Z = 100.0, BOSS_Y, BOSS_D - 1.0     # the pivot, on the boss face (1 mm embedded)
PLATE_T, PLATE_Y, PLATE_Z0, PLATE_Z1 = 8.0, 70.0, -25.0, 125.0
ARM_LEN, ARM_W, ARM_T, ARM_X = 100.0, 22.0, 7.0, 13.0         # arm in the lever's local frame (x out of the plate)
POST_R, POST_H = 12.0, 14.0
GRIP_R, GRIP_H = 10.0, 18.0
SWING_DEG = 70.0
LAMP_XS, LAMP_LEN = (-105.0, -75.0), 70.0                    # green, red; vertical strips on the boss

LEVER_FRAME = Xform.frame((0, 0, 1), (0, 1, 0), (-1, 0, 0), (LEVER_X / 1000, LEVER_Y / 1000, LEVER_Z / 1000))


def _rrect(w: float, h: float, r: float, d: float, z: float = 0.0) -> bd.Part:
    return at(bd.extrude(bd.Plane.XY * bd.RectangleRounded(w, h, r), amount=d), z=z)


def frame_solids() -> list[Solid]:
    frame = _rrect(FRAME_W, FRAME_H, FRAME_R, FRAME_D) - _rrect(OPEN_W, OPEN_H, OPEN_R, FRAME_D + 2.0, z=-1.0)
    seal = (_rrect(OPEN_W + 2 * (SEAL_IN + SEAL_W), OPEN_H + 2 * (SEAL_IN + SEAL_W), OPEN_R + SEAL_IN + SEAL_W, SEAL_T, z=FRAME_D)
            - _rrect(OPEN_W + 2 * SEAL_IN, OPEN_H + 2 * SEAL_IN, OPEN_R + SEAL_IN, SEAL_T + 2.0, z=FRAME_D - 1.0))
    rails = [at(box(2 * RAIL_HALF, RAIL_T, RAIL_D, chamfer_mm=2.0), y=sy * RAIL_Y, z=FRAME_D) for sy in (1, -1)]
    boss = at(box(BOSS_W, BOSS_H, BOSS_D, chamfer_mm=3.0), y=BOSS_Y)
    bolts = [at(prism(6, BOLT_R, BOLT_H), x=x, y=-600.0, z=FRAME_D) for x in (-280.0, -140.0, 0.0, 140.0, 280.0)]
    bolts += [at(prism(6, BOLT_R, BOLT_H), x=x, y=BOSS_Y + sy * 55.0, z=BOSS_D) for x in (-135.0, 138.0) for sy in (-1, 1)]
    return [Solid(frame, "interior_panel"), Solid(seal, "trim_black"), Solid(rails[0] + rails[1], "hull_metal"),
            Solid(boss, "interior_panel")] + [Solid(b, "trim_black") for b in bolts]


def cover_shape() -> bd.Part:
    outer = at(box(COVER_X1 - COVER_X0, FRAME_H, COVER_D, chamfer_mm=4.0), x=(COVER_X0 + COVER_X1) / 2)
    cav = at(box(CAV_X1 - CAV_X0, 2 * CAV_HH, CAV_Z1 - CAV_Z0, base_z=True), x=(CAV_X0 + CAV_X1) / 2, z=CAV_Z0)
    return outer - cav


def cover_solids(left: bool) -> list[Solid]:
    cover = cover_shape()
    bolts = [at(prism(6, 8.0, BOLT_H), x=x, y=sy * COVER_BOLT_Y, z=COVER_D) for x in COVER_BOLT_XS for sy in (1, -1)]
    shapes = [cover] + bolts
    if left:
        shapes = [s.mirror(bd.Plane.YZ) for s in shapes]
    return [Solid(shapes[0], "interior_panel")] + [Solid(b, "trim_black") for b in shapes[1:]]


def leaf_shape() -> bd.Part:
    plate = _rrect(2 * LEAF_HW, 2 * LEAF_HH, LEAF_R, LEAF_T, z=LEAF_Z0)
    recess = at(box(RECESS_W, RECESS_H, RECESS_D + 1.0), y=RECESS_Y, z=LEAF_Z1 - RECESS_D)
    return plate - recess


def leaf_solids() -> list[Solid]:
    handle = at(box(HANDLE_W, HANDLE_H, HANDLE_T, chamfer_mm=3.0), y=RECESS_Y, z=LEAF_Z1 - RECESS_D)
    return [Solid(leaf_shape(), "interior_panel"), Solid(handle, "control_interface", wear_source=True)]


def arm_shape() -> bd.Part:
    bar = at(box(ARM_T, ARM_W, ARM_LEN), x=ARM_X)
    hub = at(prism(8, 16.0, ARM_T), ry=90, x=ARM_X - ARM_T / 2)
    grip = at(prism(8, GRIP_R, GRIP_H, chamfer_top=2.0), ry=90, x=ARM_X + ARM_T / 2, z=ARM_LEN)
    return bar + hub + grip


def lever_solids() -> tuple[list[Solid], list[Solid]]:
    plate = at(box(PLATE_T, 2 * PLATE_Y, PLATE_Z1 - PLATE_Z0, chamfer_mm=1.5), x=PLATE_T / 2, z=PLATE_Z0)
    post = at(prism(8, POST_R, POST_H + PLATE_T), ry=90)
    return [Solid(plate, "interior_dark"), Solid(post, "trim_black")], [Solid(arm_shape(), "control_interface", wear_source=True)]


def _to_world(p) -> np.ndarray:
    """A point in the lever's local frame (mm) to the leaf/frame frame (mm)."""
    lx, ly, lz = p
    return np.array([LEVER_X - lz, LEVER_Y + ly, LEVER_Z + lx])


def grip_world(deg: float) -> np.ndarray:
    """The grip's centre with the arm turned `deg` about the pivot axis (local X): positive tips it down."""
    r = math.radians(deg)
    return _to_world((ARM_X + ARM_T / 2 + GRIP_H / 2, -ARM_LEN * math.sin(r), ARM_LEN * math.cos(r)))


def placements() -> list[dict]:
    out = []
    for (name, slug), x in zip((("ClosedLamp", "led_strip"), ("OpenLamp", "led_strip_alarm")), LAMP_XS):
        e = entry(slug)
        behind = e["depth_mm"]["behind_origin"] if e.get("depth_mm") else 0.0
        front = e["depth_mm"]["in_front_of_origin"] if e.get("depth_mm") else e["stand_out_mm"]
        z = BOSS_D + mount.stand_off(behind)
        out.append({"name": name, "slug": slug, "x": x, "y": BOSS_Y, "host": BOSS_D, "z": z, "offset": z - BOSS_D,
                    "front": z + front, "scale_x": LAMP_LEN / 40.0})
    return out


def _free_gap(parts: list[Solid], axis: int) -> float:
    """The clear width (axis 0) or height (axis 1) through the centre, probed on the solids with a thin slab."""
    slab = box(2000.0, 2.0, 400.0, base_z=False) if axis == 0 else box(2.0, 2000.0, 400.0, base_z=False)
    lo, hi = -1e9, 1e9
    for p in parts:
        r = p.shape & slab
        if r is None or getattr(r, "volume", 0.0) < 1e-6:
            continue
        for piece in r.solids():
            a, b = bbox_mm(piece)
            if b[axis] <= 0.0:
                lo = max(lo, b[axis])
            elif a[axis] >= 0.0:
                hi = min(hi, a[axis])
            else:
                raise AssertionError(f"a part crosses the centre of the opening along axis {axis}")
    return hi - lo


def _shift(shape: bd.Shape, dx: float) -> bd.Shape:
    return at(shape, x=dx)


def checks(frame: list[Solid], covers: dict[str, list[Solid]], leaf: list[Solid], lever_fixed: list[Solid],
           lever_arm: list[Solid], pl: list[dict]) -> dict:
    static = frame + covers["right"] + covers["left"]
    lshape = leaf[0].shape
    # Clear opening: probed on the solids that stand in the frame (the leaf is a moving part and is not in the way).
    cw = _free_gap(frame, 0)
    ch = _free_gap(frame, 1)
    expect(cw >= OPEN_MIN_W and ch >= OPEN_MIN_H, f"clear opening {cw:.0f} x {ch:.0f} mm, at least {OPEN_MIN_W:.0f} x {OPEN_MIN_H:.0f}")
    # The leaf covers the opening when shut, and clears it fully open (either hand).
    lo, hi = bbox_mm(lshape)
    expect(lo[0] <= -OPEN_W / 2 and hi[0] >= OPEN_W / 2 and lo[1] <= -OPEN_H / 2 and hi[1] >= OPEN_H / 2,
           f"shut, the leaf ({hi[0] - lo[0]:.0f} x {hi[1] - lo[1]:.0f}) covers the {OPEN_W:.0f} x {OPEN_H:.0f} opening")
    for sign, key in ((1, "right"), (-1, "left")):
        cover = covers[key][0].shape
        olo, ohi = bbox_mm(_shift(leaf_shape(), sign * TRAVEL))
        cx0, cx1 = sorted((sign * CAV_X0, sign * CAV_X1))
        expect(olo[0] >= cx0 - 0.01 and ohi[0] <= cx1 + 0.01 and olo[1] >= -CAV_HH and ohi[1] <= CAV_HH
               and olo[2] >= CAV_Z0 and ohi[2] <= CAV_Z1,
               f"{key}: the leaf at full travel ({olo[0]:.0f}..{ohi[0]:.0f}) lies inside the pocket ({cx0:.0f}..{cx1:.0f})")
        near = min(abs(olo[0]), abs(ohi[0]))
        expect(near >= OPEN_W / 2 - 0.01, f"{key}: the open leaf clears the opening (its edge at {near:.0f}, the hole to {OPEN_W / 2:.0f})")
        vol = (_shift(lshape, sign * TRAVEL) & cover).volume
        expect(vol < 1e-3, f"{key}: the open leaf clears the pocket's walls ({vol:.3f} mm3 overlap)")
        expect(CAV_X1 - OPEN_W / 2 >= POCKET_MIN, f"{key}: pocket room beside the opening {CAV_X1 - OPEN_W / 2:.0f} mm, at least {POCKET_MIN:.0f}")
        # The leaf clears the frame, the seal and the rails all along its travel.
        for step in range(0, 17):
            dx = sign * TRAVEL * step / 16
            for p in frame[:3]:
                v = (_shift(lshape, dx) & p.shape).volume
                expect(v < 1e-3, f"{key}: the leaf clears the frame at {step}/16 of its travel ({v:.3f} mm3)")
    # Nothing behind the mount face; one stand-out figure.
    parts = static + leaf
    expect_in_front(parts, SLUG)
    top = max(bbox_mm(p.shape)[1][2] for p in parts)
    arm_top = LEVER_Z + ARM_X + ARM_T / 2 + GRIP_H            # the lever's local X is world Z
    expect(LEVER_Z + bbox_mm(lever_fixed[0].shape)[0][0] > 0.0, "the lever plate stands in front of the mount face")
    stand_out = max(top, arm_top, *(p["front"] for p in pl))
    for p in parts:
        expect(bbox_mm(p.shape)[1][2] <= stand_out + 0.01, "no part stands out beyond the entry's stand-out")
    expect(bbox_mm(covers["right"][0].shape)[1][2] <= stand_out and COVER_D < 100.0,
           f"the pocket stands {COVER_D:.0f} mm out, within the entry's {stand_out:.0f}")
    # The lever: fits its plate and clears the rail at both ends; the plate lies on the boss.
    plate = lever_fixed[0].shape
    for end, deg in (("latched", SWING_DEG / 2), ("unlatched", -SWING_DEG / 2)):
        arm = at(arm_shape(), rx=deg)
        alo, ahi = bbox_mm(arm)
        expect(alo[0] > PLATE_T and alo[1] >= -PLATE_Y and ahi[1] <= PLATE_Y and alo[2] >= PLATE_Z0 and ahi[2] <= PLATE_Z1,
               f"lever arm, {end} end, lies over its plate and clear of it")
        wx0, wx1 = LEVER_X - ahi[2], LEVER_X - alo[2]
        wy0, wy1 = LEVER_Y + alo[1], LEVER_Y + ahi[1]
        expect(-BOSS_W / 2 <= wx0 and wx1 <= BOSS_W / 2 and BOSS_Y - BOSS_H / 2 <= wy0 and wy1 <= BOSS_Y + BOSS_H / 2,
               f"lever arm, {end} end, stays on the boss")
        expect(wy0 > RAIL_Y + RAIL_T / 2, f"lever arm, {end} end, clear of the top rail")
    # Reach and sight: the grip at both ends, and the handle shut and open, from the shoulder; faces seen from the eye.
    reach = {}
    for end, deg in (("latched", SWING_DEG / 2), ("unlatched", -SWING_DEG / 2)):
        g = grip_world(deg)
        d = float(np.linalg.norm(g - SHOULDER))
        reach[f"lever_{end}"] = round(d, 1)
        expect(d <= REACH, f"lever grip {end} within reach {REACH:.0f} mm of the shoulder ({d:.0f})")
        ang = _angle(EYE, g)
        expect(ang <= 70.0, f"lever grip {end} faces the eye within 70 degrees ({ang:.0f})")
    handle = np.array([0.0, RECESS_Y, LEAF_Z1 - RECESS_D + HANDLE_T])
    for state, dx in (("shut", 0.0), ("open right", TRAVEL), ("open left", -TRAVEL)):
        h = handle + np.array([dx, 0.0, 0.0])
        d = float(np.linalg.norm(h - SHOULDER))
        reach[f"handle_{state.replace(' ', '_')}"] = round(d, 1)
        expect(d <= REACH, f"handle {state} within reach {REACH:.0f} mm of the shoulder ({d:.0f})")
    expect(_angle(EYE, handle) <= 70.0, "the handle faces the eye within 70 degrees")
    # Sight lines: nothing solid between the eye and the handle or the lever grip (sampled along the ray).
    solid_parts = [p.shape for p in frame] + [leaf[0].shape]
    for name, tgt in (("handle", handle + np.array([0.0, 0.0, 1.0])), ("lever grip", grip_world(0.0))):
        for t in np.linspace(0.02, 0.98, 25):
            pt = tgt + (EYE - tgt) * t
            for s in solid_parts:
                expect(not s.is_inside(bd.Vector(*pt.tolist())), f"{name}: the line to the eye is blocked at {pt.round(0)}")
    mounts = [mount.record(p["name"], p["slug"], p["offset"], "latch boss") for p in pl]
    expect(not mount.problems(SLUG, {"mounts": mounts}, entry), "no instanced face coplanar with its host face")
    for p in pl:
        ang = _angle(EYE, np.array([p["x"], p["y"], p["host"] + 1.0]))
        expect(ang <= 70.0, f"{p['name']} faces the eye within 70 degrees ({ang:.0f})")
        expect(abs(p["x"]) <= BOSS_W / 2 and LAMP_LEN <= BOSS_H - 10.0, f"{p['name']} lies on the boss")
    px0 = LEVER_X - PLATE_Z1
    expect(max(LAMP_XS) + 5.0 < px0, f"lamps sit clear of the lever plate (plate from x={px0:.0f})")
    return {"clear_opening_mm": [round(cw, 1), round(ch, 1)], "pocket_room_mm": CAV_X1 - OPEN_W / 2, "stand_out_mm": round(stand_out, 1),
            "reach_mm": reach, "reach_limit_mm": REACH}


def _angle(eye: np.ndarray, p: np.ndarray) -> float:
    v = eye - p
    return float(np.degrees(np.arccos(v[2] / np.linalg.norm(v))))


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    frame = frame_solids()
    covers = {"right": cover_solids(False), "left": cover_solids(True)}
    leaf = leaf_solids()
    fixed, arm = lever_solids()
    pl = placements()
    figs = checks(frame, covers, leaf, fixed, arm, pl)
    rf = export_solids_glb(frame, d / f"{SLUG}_frame.glb", "SlidingWallHatchFrame")
    rr = export_solids_glb(covers["right"], d / f"{SLUG}_pocket_right.glb", "SlidingWallHatchPocketRight")
    rl = export_solids_glb(covers["left"], d / f"{SLUG}_pocket_left.glb", "SlidingWallHatchPocketLeft")
    rleaf = export_solids_glb(leaf, d / f"{SLUG}_leaf.glb", "SlidingWallHatchLeaf")
    rb = export_solids_glb(fixed, d / f"{SLUG}_latch_body.glb", "SlidingWallHatchLatchBody")
    ra = export_solids_glb(arm, d / f"{SLUG}_latch_arm.glb", "SlidingWallHatchLatchArm")
    s = Scene("SlidingWallHatch", script="res://src/interact/sliding_hatch.gd")
    noise = quiet_noise(s, 0.05, 1.0)
    s.set(".", travel_m=TRAVEL / 1000, leaf=NodePath("Leaf"), latch_lever=NodePath("Latch"), emitter=NodePath("Clank"),
          closed_lamp=NodePath("ClosedLamp"), open_lamp=NodePath("OpenLamp"), label="HATCH", noise_profile=noise)
    s.node("Frame", instance=rf["glb"])
    s.node("PocketRight", instance=rr["glb"])
    s.node("PocketLeft", instance=rl["glb"], props={"visible": False})
    s.node("Leaf")
    s.node("Panel", parent="Leaf", instance=rleaf["glb"])
    handle_z = (LEAF_Z1 - RECESS_D + HANDLE_T) / 1000
    s.node("HandleAnchor", parent="Leaf", props={"transform": Xform(origin=(0, RECESS_Y / 1000, handle_z))})
    grab_box(s, "Leaf", ((RECESS_W + 24) / 1000, (RECESS_H + 24) / 1000, 0.05),
             (0, RECESS_Y / 1000, (LEAF_Z1 - 20.0) / 1000), id_="grab_handle")
    s.node("Latch", type_="Node3D", script="res://src/interact/switch_lever.gd", props={"transform": LEVER_FRAME})
    s.set("Latch", swing_deg=SWING_DEG, pivot=NodePath("Pivot"), noise_profile=noise, label="LATCH")
    s.node("Body", parent="Latch", instance=rb["glb"])
    s.node("Pivot", parent="Latch")
    s.node("Arm", parent="Latch/Pivot", instance=ra["glb"])
    grab_box(s, "Latch", ((24 + 16) / 1000, 2 * PLATE_Y / 1000, (PLATE_Z1 - PLATE_Z0) / 1000),
             (20 / 1000, 0, (PLATE_Z0 + PLATE_Z1) / 2000), id_="grab_latch")
    for p in pl:
        xf = Xform(basis=np.column_stack([(0, p["scale_x"], 0), (-1, 0, 0), (0, 0, 1)]),
                   origin=(p["x"] / 1000, p["y"] / 1000, p["z"] / 1000))
        s.node(p["name"], instance=scene_path(p["slug"]), props={"transform": xf})
    sound = s.ext("Resource", "res://src/noise/sound_types/hatch_clank.tres")
    s.node("Clank", type_="Node", script="res://src/noise/sound_emitter.gd", props={"sound_type": sound})
    s.node("OperatorEye", props={"transform": Xform(origin=tuple(float(v) / 1000 for v in EYE))})
    s.write(d / f"{SLUG}.tscn")
    tris = rf["triangles"] + max(rr["triangles"], rl["triangles"]) + rleaf["triangles"] + rb["triangles"] + ra["triangles"] \
        + sum(entry(p["slug"])["triangles"] for p in pl)
    expect(tris <= TRIANGLE_BUDGET, f"panel within the {TRIANGLE_BUDGET:,} triangle budget ({tris})")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "panel",
        "summary": "Sliding wall hatch: a rounded-rectangle frame with a 0.61 x 1.11 m opening on the bulkhead face, rails, a "
                   "rubber seal, bolts, and a leaf that slides 0.635 m along X into a pocket cover beside the frame. A "
                   "latch boss above carries the orange lever latch and the green (shut) and red (open) lamp strips; the "
                   "leaf has an orange recessed grab handle. SlidingHatch on the root: unlatch with the lever, then drag or "
                   "click the handle. Built for both hands.",
        "tags": ["panel", "hatch", "sliding", "wall hatch", "door", "leaf", "lever", "latch", "sub hatch family"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": "SlidingHatch", "values": "0 shut .. 1 open (the leaf slides 0.635 m along X)",
                      "signal": "value_changed; hatch_opened, hatch_closed, clanked, latched_changed",
                      "wire": {"leaf": "Leaf (own GLB, slide axis through its origin on X)",
                               "latch": "Latch (SwitchLever; down is latched, up unlatched) is the `latch_lever`",
                               "lamps": "ClosedLamp (green) and OpenLamp (red) are the `closed_lamp` and `open_lamp`",
                               "sound": "Clank (SoundEmitter of hatch_clank.tres) is the `emitter`",
                               "ladder": "gate() / is_open() for ClimbTransit.gate",
                               "eye": "OperatorEye (0.5 m out, 0.35 m up); HandleAnchor on the leaf"}},
        "footprint_mm": [2 * COVER_X1, FRAME_H / 2 + BOSS_Y + BOSS_H / 2],
        "stand_out_mm": figs["stand_out_mm"],
        "mount": "back on Z=0 against the bulkhead, centred on the opening (X, Y); operator toward +Z; the pocket cover stands "
                 "beside the frame (right by default, `PocketLeft` for the other hand); needs 0.665 m of wall beside the opening",
        "set_on_instance": {"handedness": "1 (leaf slides to +X, pocket right) or -1 (left)",
                            "PocketRight.visible / PocketLeft.visible": "show the pocket on the side the leaf slides to; hide the other",
                            "start_latched": "true by default"},
        "operator_eye_m": [float(v) / 1000 for v in EYE],
        "reach_m": REACH / 1000,
        "mounts": [mount.record(p["name"], p["slug"], p["offset"], "latch boss") for p in pl],
        "uses": list(USES),
        "triangles": tris,
        "triangle_budget": TRIANGLE_BUDGET,
        "checks": figs,
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    eye = [round(float(v) / 1000, 3) for v in EYE]
    cams = [
        {"name": "concept_front_three_quarter", "pos": [1.7, 0.5, 2.6], "look_at": [0.35, 0.1, 0.0], "fov": 45.0},
        {"name": "concept_front", "pos": [0.0, 0.0, 5.0], "look_at": [0.0, 0.0, 0.0], "ortho": 2.2},
        {"name": "operator_eye", "pos": eye, "look_at": [0.0, 0.2, 0.0], "fov": 100.0},
        {"name": "operator_eye_red", "pos": eye, "look_at": [0.0, 0.2, 0.0], "fov": 100.0, "light": "red"},
        {"name": "profile_right", "pos": [5.0, 0.0, 0.3], "look_at": [0.0, 0.0, 0.3], "ortho": 2.2},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
