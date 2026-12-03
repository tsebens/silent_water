"""pressure_hatch: a round pressure hatch (a panel). Brief: assets/models/panels/pressure_hatch/brief.yaml (concept #2004).

A raised coaming ring round a 0.70 m clear opening, standing out of the mount face (Z=0, centred on the opening, the operator
on +Z). A thick round leaf, its own GLB with the hinge axis (a line along Y) through its origin, shuts behind the face and
swings outward (-Z, against the water) about 100 degrees. An orange hand wheel (its own GLB, turning about Z) on a boss in
the middle of the leaf's face works it; dogs ring the leaf's rim. The root is a `PressureHatch` (#2121): a local `Valve`
node carries the wheel. A lamp housing beside the frame holds a green lamp (sealed) and a red strip (open).

One asset serves roof and floor hatches: it always opens outward, the sub places it upright or inverted.

The leaf shuts 12 mm behind the face (its rim meets the seal ring at Z=0) so that, hinged about its front plane, nothing of the
leaf body is ever in front of Z=0; only the wheel, boss and dogs stand proud of the leaf, inside the coaming's bore.

Frame (mm): X right, Y up, origin at the opening's centre, Z out of the mount face toward the operator. Hinge on the
operator's left (X < 0); the leaf extends toward +X from its axis.
"""
import json
import math

import numpy as np
import build123d as bd

from cadkit import mount
from cadkit.solids import Solid, at, bbox_mm, box, expect, expect_in_front, export_solids_glb, prism
from cadkit.library import entry, note, out_dir, quiet_noise, res, scene_path, write_entry
from cadkit.tscn import NodePath, Scene, Xform, grab_box

SLUG, GROUP = "pressure_hatch", "panels"
USES: list[str] = ["indicator_lamp", "led_strip_alarm"]
TRIANGLE_BUDGET = 4000
SIDES = 40                                       # sides of every round part (flat-to-flat figures below)

# The brief's constraints.
OPEN_D = 700.0                                   # clear opening
OPEN_DEG = 100.0
EYE = np.array([0.0, -300.0, 700.0])             # operator_eye_m
SHOULDER = EYE - np.array([0.0, 250.0, 0.0])
REACH = 1100.0
WHEEL_TURNS = 2.0                                # Valve.turns_full_range

# The coaming and seal.
COAMING_D, COAMING_H = 880.0, 70.0               # outside diameter; stand-out of the ring
BORE_D = 780.0                                   # the coaming's hole; the seal narrows it to the opening
SEAL_T = 10.0
CHAMFER = 6.0

# The leaf (leaf frame: hinge axis along Y through the origin, front plane at Z=0, body behind it, centre at +X).
LEAF_D, LEAF_T = 780.0, 60.0
LEAF_GAP = 12.0                                  # the leaf's front plane sits this far behind the face
HINGE_X = LEAF_D / 2                             # the axis, from the opening's centre: at the leaf's edge, on its left
PLATE_D, PLATE_T = 640.0, 8.0                    # raised face plate
RIM_H = LEAF_GAP                                 # the rim ring, same ring as the seal, meets it at Z=0
BARREL_R, BARREL_H = 10.0, 100.0
BARREL_YS = (-130.0, 130.0)
BOSS_R, BOSS_H = 55.0, 40.0                      # wheel boss on the plate
DOGS, DOG_R0, DOG_R1, DOG_W, DOG_H = 8, 285.0, 340.0, 40.0, 14.0

# The wheel (its own frame: turning axis Z through the origin, base on Z=0).
WHEEL_R, WHEEL_IN_R, WHEEL_RIM_H = 105.0, 93.0, 14.0
WHEEL_HUB_R, WHEEL_HUB_H = 24.0, 30.0
SPOKES, SPOKE_W, SPOKE_H = 4, 16.0, 10.0
WHEEL_Z = PLATE_T + BOSS_H                       # the wheel's base on the leaf
GRAB_MARGIN = 10.0

# The lamp housing, beside the frame on the free (+X) side.
HOUSE_X0, HOUSE_X1, HOUSE_H, HOUSE_T = COAMING_D / 2 + 20.0, COAMING_D / 2 + 150.0, 260.0, 24.0
LAMP_X, LAMP_SCALE = (HOUSE_X0 + HOUSE_X1) / 2, 2.0
LAMPS = [("ClosedLamp", "indicator_lamp", 75.0, LAMP_SCALE), ("OpenLamp", "led_strip_alarm", -75.0, 1.5)]


def rad(flat_to_flat: float) -> float:
    """The corner radius of a SIDES-gon with the given flat-to-flat diameter."""
    return flat_to_flat / 2 / math.cos(math.pi / SIDES)


def disc(d: float, h: float, chamfer_top: float = 0.0) -> bd.Part:
    return prism(SIDES, rad(d), h, chamfer_top=chamfer_top)


def ring(d_out: float, d_in: float, h: float, chamfer: float = 0.0) -> bd.Shape:
    r = disc(d_out, h) - disc(d_in, h)
    if chamfer > 0:
        r = bd.chamfer(r.faces().sort_by(bd.Axis.Z)[-1].edges(), chamfer)
    return r


def _along_y(r: float, y0: float, y1: float, x: float, z: float, sides: int = 12) -> bd.Shape:
    return at(prism(sides, r, y1 - y0), rx=-90, x=x, y=y0, z=z)


def frame_solids() -> list[Solid]:
    """The static frame, in the scene's frame. Everything is in front of Z=0."""
    coaming = ring(COAMING_D, BORE_D, COAMING_H, CHAMFER)
    seal = ring(BORE_D, OPEN_D, SEAL_T)
    house = at(box(HOUSE_X1 - HOUSE_X0, HOUSE_H, HOUSE_T, chamfer_mm=3.0), (HOUSE_X0 + HOUSE_X1) / 2, 0.0, 0.0)
    brackets = [at(box(56.0, 90.0, 20.0, chamfer_mm=3.0), -HINGE_X - 10.0, y, COAMING_H) for y in BARREL_YS]
    knuckles = [_along_y(14.0, y - 45.0, y + 45.0, -HINGE_X - 10.0, COAMING_H + 34.0) for y in BARREL_YS]
    bolt_r = (COAMING_D + BORE_D) / 4
    bolts = [at(prism(6, 9.0, 6.0), bolt_r * math.cos(math.radians(a)), bolt_r * math.sin(math.radians(a)), COAMING_H)
             for a in range(15, 360, 30) if not 150 <= a <= 210]
    house_bolts = [at(prism(6, 6.0, 4.0), x, y, HOUSE_T) for x in (HOUSE_X0 + 14.0, HOUSE_X1 - 14.0) for y in (-HOUSE_H / 2 + 14.0, HOUSE_H / 2 - 14.0)]
    return ([Solid(coaming, "hull_metal"), Solid(seal, "trim_black"), Solid(house, "interior_dark")]
            + [Solid(b, "hull_metal") for b in brackets] + [Solid(k, "trim_black") for k in knuckles]
            + [Solid(b, "trim_black") for b in bolts + house_bolts])


def leaf_body_solids() -> list[Solid]:
    """The leaf, in the leaf's frame."""
    cx = HINGE_X
    slab = at(disc(LEAF_D, LEAF_T), cx, 0.0, -LEAF_T)
    slab = bd.chamfer(slab.faces().sort_by(bd.Axis.Z)[0].edges(), 5.0)
    plate = at(disc(PLATE_D, PLATE_T), cx, 0.0, 0.0)
    rim = at(ring(LEAF_D, OPEN_D, RIM_H), cx, 0.0, 0.0)
    boss = at(prism(16, BOSS_R, BOSS_H, chamfer_top=4.0), cx, 0.0, PLATE_T)
    barrels = [_along_y(BARREL_R, y - BARREL_H / 2, y + BARREL_H / 2, 0.0, 0.0) for y in BARREL_YS]
    dogs = []
    for k in range(DOGS):
        a = 360.0 / DOGS * k + 360.0 / DOGS / 2
        dog = at(box(DOG_R1 - DOG_R0, DOG_W, DOG_H, chamfer_mm=3.0), (DOG_R0 + DOG_R1) / 2, 0.0, PLATE_T)
        dogs.append(at(at(dog, 0, 0, 0, rz=a), cx, 0.0, 0.0))
    return ([Solid(slab, "hull_metal"), Solid(plate, "interior_panel"), Solid(rim, "trim_black")]
            + [Solid(b, "hull_metal") for b in barrels] + [Solid(boss, "hull_metal")] + [Solid(d, "control_interface") for d in dogs])


def wheel_solids() -> list[Solid]:
    rim = prism(24, WHEEL_R, WHEEL_RIM_H) - prism(24, WHEEL_IN_R, WHEEL_RIM_H)
    hub = prism(12, WHEEL_HUB_R, WHEEL_HUB_H, chamfer_top=3.0)
    wheel = rim + hub
    for k in range(SPOKES // 2):
        wheel = wheel + at(box(2 * (WHEEL_IN_R + 2), SPOKE_W, SPOKE_H), z=2.0, rz=180.0 / SPOKES * 2 * k)
    expect(len(wheel.solids()) == 1, "wheel is one solid")
    lo, hi = bbox_mm(wheel)
    expect(abs(lo[0] + hi[0]) < 1.0 and abs(lo[2]) < 0.01, "wheel centred on its axis, base on the origin plane")
    return [Solid(wheel, "control_interface")]


def _depth(slug: str) -> tuple[float, float]:
    e = entry(slug)
    d = e.get("depth_mm")
    return (d["behind_origin"], d["in_front_of_origin"]) if d else (0.0, e["stand_out_mm"])


def lamp_placements() -> list[dict]:
    out = []
    for name, slug, y, sc in LAMPS:
        b, fr = _depth(slug)
        z = HOUSE_T + mount.stand_off(b * sc)
        out.append({"name": name, "slug": slug, "x": LAMP_X, "y": y, "scale": sc, "host": HOUSE_T, "z": z,
                    "offset": z - HOUSE_T, "front": z + fr * sc})
    return out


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
    return not any(_inside(shapes, a + (b - a) * (k * step_mm / length)) for k in range(n))


def _overlap(a: bd.Shape, b: bd.Shape) -> float:
    """Volume (mm3) shared by two shapes, 0 when their boxes do not meet."""
    ba, bb = a.bounding_box(), b.bounding_box()
    if (ba.max.X < bb.min.X or bb.max.X < ba.min.X or ba.max.Y < bb.min.Y or bb.max.Y < ba.min.Y
            or ba.max.Z < bb.min.Z or bb.max.Z < ba.min.Z):
        return 0.0
    r = a.intersect(b)
    return float(r.volume) if r is not None else 0.0


def checks(frame: list[Solid], leaf: list[Solid], wheel: list[Solid], pl: list[dict]) -> dict:
    hx, zh = -HINGE_X, -LEAF_GAP
    axis = bd.Axis((hx, 0.0, zh), (0.0, 1.0, 0.0))
    leaf_scene = [at(s.shape, hx, 0.0, zh) for s in leaf]
    n_body = 3 + len(BARREL_YS)                       # slab, plate, rim, barrels; then the boss and the dogs stand proud
    body, dogs = leaf_scene[:n_body], leaf_scene[n_body:]
    wheel_scene = [at(s.shape, hx + HINGE_X, 0.0, zh + WHEEL_Z) for s in wheel]
    fshapes = [s.shape for s in frame]
    expect_in_front(frame, SLUG)                      # nothing of the frame behind the mount face

    # Clear opening: the narrowest across the coaming's depth, along X and Y.
    probes = [(_clear_extent(fshapes, 0, [0.0, 0.0, zq], 500.0), _clear_extent(fshapes, 1, [0.0, 0.0, zq], 500.0))
              for zq in (1.0, 5.0, 30.0, 65.0)]
    wd, ht = min(p[0] for p in probes), min(p[1] for p in probes)
    expect(wd >= OPEN_D - 1.0 and ht >= OPEN_D - 1.0, f"clear opening {wd:.1f} x {ht:.1f} mm; the brief says at least {OPEN_D:.0f}")

    # The leaf covers the opening with the seal: it is wider than the seal's outer edge, and its rim meets the seal at Z=0.
    lo_b = [bbox_mm(s) for s in body]
    expect(LEAF_D >= BORE_D - 0.01 and LEAF_D / 2 - OPEN_D / 2 >= 30.0, f"leaf {LEAF_D:.0f} mm covers the {OPEN_D:.0f} opening and its seal")
    leaf_x0 = min(b[0][0] for b in lo_b)
    leaf_x1 = max(b[1][0] for b in lo_b)
    expect(leaf_x0 <= -BORE_D / 2 + 0.5 and leaf_x1 >= BORE_D / 2 - 0.5, f"leaf spans X {leaf_x0:.1f}..{leaf_x1:.1f}, over the seal ring")
    rim_top = bbox_mm(body[2])[1][2]
    expect(abs(rim_top) <= 0.01, f"the leaf's rim meets the seal ring at the face (Z {rim_top:.2f})")

    # The swing: at both ends and between, no leaf body in front of the face, and the proud parts clear the frame.
    expect(OPEN_DEG >= 95.0, f"leaf travel {OPEN_DEG:.0f} degrees")
    swept_front, swept_behind = 0.0, 0.0
    proud_front = max(bbox_mm(s)[1][2] for s in dogs + wheel_scene)
    for deg in list(np.arange(0.0, OPEN_DEG + 0.01, 10.0)):
        for s in body:
            lo, hi = bbox_mm(s.rotate(axis, deg))
            expect(hi[2] <= 0.01, f"leaf body reaches {hi[2]:.2f} mm in front of the face at {deg:.0f} degrees: it would meet the coaming")
            swept_behind = min(swept_behind, lo[2])
    for deg in (0.0, 15.0, 30.0, 45.0, 60.0, 80.0, OPEN_DEG):
        proud = [s.rotate(axis, deg) for s in dogs + wheel_scene]
        for p in proud:
            lo, hi = bbox_mm(p)
            swept_front = max(swept_front, hi[2])
            swept_behind = min(swept_behind, lo[2])
            for fs, f in zip(fshapes, frame):
                v = _overlap(p, fs)
                expect(v < 1.0, f"at {deg:.0f} degrees the wheel or a dog hits the frame ({f.role}, {v:.0f} mm3)")
    stand_out = max(max(bbox_mm(s.shape)[1][2] for s in frame), swept_front, proud_front)
    expect(stand_out <= 120.0, f"stands {stand_out:.1f} mm out of the face")
    # Open at the full angle, the leaf body lies outside the opening's column.
    open_body = [s.rotate(axis, OPEN_DEG) for s in body]
    xs_hi = max(bbox_mm(s)[1][0] for s in open_body)
    expect(xs_hi <= -OPEN_D / 2 + 0.01, f"open, the leaf body spans to X {xs_hi:.1f}; it must lie outside the opening (|X| >= {OPEN_D / 2:.0f})")

    # The wheel and its swept circle are within the leaf's face; dogs clear of the wheel; boss carries the wheel.
    expect(WHEEL_R + 20.0 <= PLATE_D / 2 and WHEEL_R < DOG_R0 - 20.0, "wheel circle within the face plate and inside the ring of dogs")
    for deg in (0.0, -WHEEL_TURNS * 360.0 / 2, -WHEEL_TURNS * 360.0):
        lo, hi = bbox_mm(at(wheel[0].shape, rz=deg))
        reach = max(abs(lo[0]), abs(hi[0]), abs(lo[1]), abs(hi[1]))
        expect(reach <= WHEEL_R + 0.5, f"wheel inside its swept disc at {deg:.0f} degrees")
    expect(WHEEL_Z >= PLATE_T + BOSS_H - 0.01 and BOSS_R > WHEEL_HUB_R, "the wheel sits on its boss")
    expect(WHEEL_Z + max(WHEEL_HUB_H, WHEEL_RIM_H) - LEAF_GAP <= COAMING_H, "the wheel stays inside the coaming's height")
    # How far the open wheel reaches into the opening's column (information for the entry).
    xw = max(bbox_mm(s.rotate(axis, OPEN_DEG))[1][0] for s in wheel_scene)
    intrusion = max(0.0, xw + OPEN_D / 2)

    # The lamp housing is outside the swing: beyond the coaming, on the free side, and nothing swept meets it (checked above).
    hb = bbox_mm(frame[2].shape)
    expect(hb[0][0] >= COAMING_D / 2 and hb[0][0] > xs_hi + OPEN_D and hb[1][2] <= stand_out, "lamp housing beside the coaming, outside the swing")

    # Reach and sight lines.
    pts = {"wheel_centre": np.array([0.0, 0.0, -LEAF_GAP + WHEEL_Z + WHEEL_HUB_H])}
    for k, a in enumerate((0, 90, 180, 270)):
        pts[f"wheel_rim_{a}"] = np.array([WHEEL_R * math.cos(math.radians(a)), WHEEL_R * math.sin(math.radians(a)),
                                          -LEAF_GAP + WHEEL_Z + WHEEL_RIM_H])
    for lp in pl:
        pts[lp["name"]] = np.array([lp["x"], lp["y"], lp["z"]])
    reach = {k: round(float(np.linalg.norm(p - SHOULDER)), 1) for k, p in pts.items()}
    for k, d in reach.items():
        expect(d <= REACH, f"{k} is {d:.0f} mm from the shoulder; reach is {REACH:.0f}")
    eye_wheel = float(np.linalg.norm(pts["wheel_centre"] - EYE))
    expect(eye_wheel <= REACH, f"the wheel is {eye_wheel:.0f} mm from the eye; reach is {REACH:.0f}")
    blockers = fshapes + body
    for k, p in pts.items():
        expect(_seg_clear(blockers, EYE, p), f"no line of sight from the operator's eye to {k}")
    for lp in pl:
        v = EYE - np.array([lp["x"], lp["y"], lp["z"] + 1.0])
        a = float(np.degrees(np.arccos(v[2] / np.linalg.norm(v))))
        expect(a <= 70.0, f"{lp['name']} faces the eye within 70 degrees ({a:.0f})")
    mounts = [mount.record(lp["name"], lp["slug"], lp["offset"], "lamp housing") for lp in pl]
    expect(not mount.problems(SLUG, {"mounts": mounts}, entry), "no instanced face coplanar with its host face")
    for lp in pl:
        expect(HOUSE_X0 + 20.0 <= lp["x"] <= HOUSE_X1 - 20.0 and abs(lp["y"]) <= HOUSE_H / 2 - 20.0, f"{lp['name']} inside the lamp housing")

    lo = [min(bbox_mm(s.shape)[0][i] for s in frame) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in frame) for i in range(3)]
    return {"width_mm": round(hi[0] - lo[0], 1), "height_mm": round(hi[1] - lo[1], 1), "clear_opening_mm": round(min(wd, ht), 1),
            "stand_out_mm": round(stand_out, 1), "swept_behind_mm": round(-swept_behind, 1), "open_deg": OPEN_DEG,
            "wheel_intrusion_open_mm": round(intrusion, 1), "reach_mm": reach, "reach_limit_mm": REACH,
            "eye_to_wheel_mm": round(eye_wheel, 1), "frame_x_mm": [round(lo[0], 1), round(hi[0], 1)], "mounts": mounts}


def _plain(v):
    return json.loads(json.dumps(v, default=float))


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    frame, leaf, wheel, pl = frame_solids(), leaf_body_solids(), wheel_solids(), lamp_placements()
    figs = checks(frame, leaf, wheel, pl)
    rf = export_solids_glb(frame, d / f"{SLUG}_frame.glb", "PressureHatchFrame")
    rl = export_solids_glb(leaf, d / f"{SLUG}_leaf.glb", "PressureHatchLeaf")
    rw = export_solids_glb(wheel, d / f"{SLUG}_wheel.glb", "PressureHatchWheel")
    s = Scene("PressureHatch", script="res://src/interact/pressure_hatch.gd")
    s.node("Frame", instance=rf["glb"])
    s.node("Leaf", instance=None, props={"transform": Xform(origin=(-HINGE_X / 1000, 0.0, -LEAF_GAP / 1000))})
    s.node("Body", parent="Leaf", instance=rl["glb"])
    s.node("Wheel", parent="Leaf", script="res://src/interact/valve.gd",
           props={"transform": Xform(origin=(HINGE_X / 1000, 0.0, WHEEL_Z / 1000))})
    s.node("Rim", parent="Leaf/Wheel", instance=rw["glb"])
    s.set("Leaf/Wheel", noise_profile=quiet_noise(s, 0.1, 1.0), wheel=NodePath("Rim"), turns_full_range=WHEEL_TURNS, label="WHEEL")
    side = 2 * (WHEEL_R + GRAB_MARGIN) / 1000
    top = max(WHEEL_HUB_H, WHEEL_RIM_H) / 1000
    grab_box(s, "Leaf/Wheel", (side, side, top + 0.01), (0.0, 0.0, (top + 0.01) / 2 - 0.0))
    for lp in pl:
        sc = lp["scale"]
        s.node(lp["name"], instance=scene_path(lp["slug"]),
               props={"transform": Xform(basis=np.diag([sc, sc, sc]), origin=(lp["x"] / 1000, lp["y"] / 1000, lp["z"] / 1000))})
    s.node("Clank", type_="Node", script="res://src/noise/sound_emitter.gd",
           props={"sound_type": s.ext("Resource", "res://src/noise/sound_types/hatch_clank.tres")})
    s.node("OperatorEye", props={"transform": Xform(origin=tuple(float(v) / 1000 for v in EYE))})
    s.set(".", leaf=NodePath("Leaf"), wheel=NodePath("Leaf/Wheel"), closed_lamp=NodePath("ClosedLamp"), open_lamp=NodePath("OpenLamp"),
          emitter=NodePath("Clank"), hinge_side=1, open_angle_deg=OPEN_DEG, label="HATCH", noise_profile=quiet_noise(s))
    s.write(d / f"{SLUG}.tscn")
    tris = rf["triangles"] + rl["triangles"] + rw["triangles"] + sum(entry(p["slug"])["triangles"] for p in pl)
    expect(tris <= TRIANGLE_BUDGET, f"within the {TRIANGLE_BUDGET:,} triangle budget ({tris})")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "panel",
        "summary": "Round pressure hatch: a 0.70 m clear opening in a raised grey coaming with a rubber seal, closed by a thick round "
                   "leaf on a side hinge (left) that swings outward (-Z, against the water, 100 degrees). An orange hand wheel on the "
                   "leaf (own GLB, Valve) works it; orange dogs ring the rim. A lamp housing beside the frame holds a green lamp "
                   "(sealed) and a red strip (open). Root is PressureHatch. One asset for roof and floor hatches (place upright or inverted).",
        "tags": ["panel", "hatch", "pressure hatch", "round", "coaming", "hand wheel", "hinged", "roof hatch", "floor hatch", "deck hatch"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": "PressureHatch", "wire": {
            "root": "PressureHatch: `leaf`=Leaf, `wheel`=Leaf/Wheel (Valve), `closed_lamp`=ClosedLamp, `open_lamp`=OpenLamp, `emitter`=Clank "
                    "(hatch_clank.tres); starts latched, turning the wheel unlatches and opens; gate() is the ladder hand-off",
            "wheel": "Leaf/Wheel/Grab (layer 2): circle the mouse; the wheel GLB is Leaf/Wheel/Rim",
            "eye": "OperatorEye (0.7 m in front of the leaf, 0.3 m below the opening's centre)"}},
        "footprint_mm": [figs["width_mm"], figs["height_mm"]],
        "stand_out_mm": figs["stand_out_mm"],
        "depth_mm": _plain({"behind_origin": figs["swept_behind_mm"], "in_front_of_origin": figs["stand_out_mm"]}),
        "mount": "mount face on Z=0, centred on the opening (X, Y); interior side (wheel, dogs, lamps) toward +Z; the leaf and its outward swing toward -Z",
        "clear_opening_mm": figs["clear_opening_mm"],
        "operator_eye_m": [float(v) / 1000 for v in EYE],
        "reach_m": REACH / 1000,
        "mounts": _plain(figs["mounts"]),
        "uses": list(USES),
        "triangles": tris,
        "triangle_budget": TRIANGLE_BUDGET,
        "triangles_by_part": {"frame": rf["triangles"], "leaf": rl["triangles"], "wheel": rw["triangles"], "total": tris},
        "checks": _plain({k: v for k, v in figs.items() if k != "mounts"}),
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    eye = [round(float(v) / 1000, 3) for v in EYE]
    cams = [
        {"name": "concept_shaft_down", "pos": [0.9, 1.0, 1.6], "look_at": [-0.15, 0.0, 0.0], "fov": 50.0},
        {"name": "concept_front", "pos": [0.0, 0.0, 3.0], "look_at": [0.0, 0.0, 0.0], "fov": 40.0},
        {"name": "operator_eye", "pos": eye, "look_at": [0.0, 0.0, 0.0], "fov": 75.0},
        {"name": "operator_eye_red", "pos": eye, "look_at": [0.0, 0.0, 0.0], "fov": 75.0, "light": "red"},
        {"name": "profile_right", "pos": [4.0, 0.0, 0.0], "look_at": [0.0, 0.0, 0.0], "ortho": 1.6},
        {"name": "front", "pos": [0.0, 0.0, 4.0], "look_at": [0.0, 0.0, 0.0], "ortho": 1.6},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
