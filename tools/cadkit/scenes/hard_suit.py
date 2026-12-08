"""hard_suit: the upper body of the one-atmosphere hard suit (equipment). Concept #1908, arc #1911.

A domed helmet with a wide dark visor and lamps, a rounded rigid torso with chest hoses and orange tabs, shoulder shells, and a
backpack with orange straps and two downward nozzles. Arc #1912 adds thick rigid-segment arms and legs, black rubberised joint
covers (shoulder, elbow, wrist, hip, knee, ankle), gloved hands, heavy boots with orange tabs and an upper-arm band per arm
(its own surface, role crew_band_1). Every limb piece is a separate named solid (see `limb_parts`)
and arc #1913 skins everything to the shared crew skeleton (`skeleton()`, docs/crew_skeleton.md) in one GLB, `hard_suit.glb`. Neutral pose, arms slightly away from the body. Anchors (Marker3D) mark the crew number: chest, both shoulders and the helmet's back.

Frame (mm): feet on Y=0 (the suit stands about 2.1 m tall), centred on X and Z, front toward +Z. The torso's mid-plane is Z=0.
"""
import json
import math

import numpy as np
import build123d as bd

from cadkit.skeleton import Bone, Chain, Rigid, Skeleton
from cadkit.skin_checks import check_skinned_glb, expect_bone_count
from cadkit.solids import Solid, at, bbox_mm, box, expect, export_solids_glb, prism, surfaces
from cadkit.library import note, out_dir, res, write_entry
from cadkit.tscn import Scene, Xform, rot_y

SLUG, GROUP = "hard_suit", "equipment"
USES: list[str] = []

SUIT_H = 2100.0                                  # the helmet's top
HELMET_TOL = 30.0

# Helmet.
DOME_R, DOME_Y = 235.0, 1850.0                   # dome centre height; top = 2085, ribs lift it to about 2100
VISOR_RX, VISOR_RY, VISOR_Y, VISOR_Z = 185.0, 138.0, 1835.0, 170.0
COLLAR_R, COLLAR_Y0, COLLAR_H = 215.0, 1665.0, 70.0

# Torso: a rounded rigid shell. Y from the waist to the neck.
TORSO_W, TORSO_H, TORSO_D = 580.0, 520.0, 360.0
TORSO_Y = 1450.0                                 # centre
WAIST_W, WAIST_H, WAIST_D, WAIST_Y = 500.0, 260.0, 320.0, 1060.0
SHOULDER_X, SHOULDER_Y = 365.0, 1645.0
SHOULDER_W, SHOULDER_H, SHOULDER_D = 200.0, 170.0, 310.0

# Backpack: behind the torso, narrower than it.
PACK_W, PACK_H, PACK_D, PACK_Y = 460.0, 540.0, 240.0, 1465.0
PACK_Z0 = -TORSO_D / 2                           # the pack's front face against the torso's back
NOZZLE_R, NOZZLE_H, NOZZLE_X = 62.0, 140.0, 105.0
NOZZLE_TILT = 10.0                               # degrees, toward the back

# Limbs (mm). Joint centres; the arm hangs from the shoulder, angled out ARM_SPLAY degrees about Z.
ARM_SPLAY = 9.0
UPPER_ARM_L, FOREARM_L = 300.0, 290.0
ARM_R, FOREARM_R, JOINT_R = 100.0, 86.0, 112.0
HIP_X, HIP_Y = 140.0, 940.0
THIGH_L, SHIN_L = 430.0, 400.0
THIGH_R, SHIN_R, LEG_JOINT_R = 128.0, 106.0, 136.0
ANKLE_Y = 150.0
BOOT_L, BOOT_W, BOOT_H = 430.0, 230.0, 170.0
BAND_H = 70.0

HOSE_R = 20.0
LAMP = 42.0


def vprism(sides: int, r: float, h: float, x: float, y0: float, z: float, role_rot: float = 0.0) -> bd.Shape:
    """A polygonal cylinder standing on +Y from y0."""
    p = prism(sides, r, h)                       # along +Z; rotate so Z goes to +Y
    p = at(p, rx=-90.0)
    return at(p, x, y0, z, rz=role_rot)


def hose(x0: float, y0: float, z0: float, x1: float, y1: float, z1: float, r: float = HOSE_R) -> bd.Shape:
    """A straight hose run between two points (mm): an 8-sided prism along the line."""
    a, b = np.array([x0, y0, z0]), np.array([x1, y1, z1])
    d = b - a
    length = float(np.linalg.norm(d))
    p = prism(8, r, length)                      # along +Z from the origin
    u = d / length
    ry = math.degrees(math.atan2(u[0], u[2]))
    rx = -math.degrees(math.asin(u[1]))
    return bd.Location((float(a[0]), float(a[1]), float(a[2])), (0, 0, 0)) * bd.Rot(rx, ry, 0) * p


def seg(r: float, length: float, x: float, y: float, z: float = 0.0, sides: int = 12) -> bd.Shape:
    """A rigid segment: a polygonal cylinder hanging down from (x, y), length mm."""
    return vprism(sides, r, length, x, y - length, z)


def limb_parts() -> dict[str, Solid]:
    """Every limb solid by name: rigid segments, joint covers, hands, boots, bands. Left is -X, right +X."""
    grey, dark, orange, black = "interior_panel", "interior_dark", "control_interface", "trim_black"
    smooth = dict(shading="smooth")
    parts: dict[str, Solid] = {}
    for side, sx in (("L", -1), ("R", 1)):
        # Arm: a chain hanging from the shoulder, tilted out by ARM_SPLAY about Z (the pivot is the shoulder joint).
        sh = np.array([sx * SHOULDER_X, SHOULDER_Y - SHOULDER_H / 2 - 20.0])
        tilt = sx * ARM_SPLAY
        def arm_pt(d: float) -> tuple[float, float]:
            a = math.radians(ARM_SPLAY)
            return float(sh[0] + sx * d * math.sin(a)), float(sh[1] - d * math.cos(a))
        def place(shape: bd.Shape, d: float) -> bd.Shape:
            """Move a shape modelled with its top at the origin down the arm by d and tilt it."""
            x, y = arm_pt(d)
            return at(shape, x, y, 0.0, rz=tilt)
        def hang(shape: bd.Shape, d: float) -> bd.Shape:
            return place(shape, d)
        d_el = UPPER_ARM_L
        d_wr = UPPER_ARM_L + FOREARM_L
        parts[f"shoulder_joint_{side}"] = Solid(hang(at(bd.Sphere(JOINT_R, align=(bd.Align.CENTER,) * 3), 0, -20, 0), 0), black, **smooth, bind=Chain((f"shoulder_{side}", f"upper_arm_{side}")))
        parts[f"upper_arm_{side}"] = Solid(hang(vprism(12, ARM_R, UPPER_ARM_L - 2 * 40, 0, -(UPPER_ARM_L - 40), 0), 0), grey, **smooth, bind=Rigid(f"upper_arm_{side}"))
        parts[f"band_{side}"] = Solid(hang(vprism(12, ARM_R + 8, BAND_H, 0, -150 - BAND_H / 2, 0), 0), "crew_band_1", **smooth, bind=Rigid(f"upper_arm_{side}"))
        parts[f"elbow_joint_{side}"] = Solid(hang(at(bd.Sphere(JOINT_R - 6, align=(bd.Align.CENTER,) * 3), 0, 0, 0), d_el), black, **smooth, bind=Chain((f"upper_arm_{side}", f"forearm_{side}")))
        parts[f"forearm_{side}"] = Solid(hang(vprism(12, FOREARM_R, FOREARM_L - 2 * 40, 0, -(FOREARM_L - 40), 0), d_el), grey, **smooth, bind=Rigid(f"forearm_{side}"))
        parts[f"wrist_joint_{side}"] = Solid(hang(vprism(12, FOREARM_R * 0.8, 50, 0, -25, 0), d_wr), black, **smooth, bind=Chain((f"forearm_{side}", f"hand_{side}")))
        # Gloved hand: a palm block and four finger blocks, a thumb.
        hand = [box(130, 100, 60, 14, base_z=False)]
        hand = at(hand[0], 0, -60, 0)
        parts[f"hand_{side}"] = Solid(hang(hand, d_wr), dark, **smooth, bind=Rigid(f"hand_{side}"))
        fingers = at(box(120, 90, 50, 14, base_z=False), 0, -165, 0)
        parts[f"fingers_{side}"] = Solid(hang(fingers, d_wr), dark, **smooth, bind=Rigid(f"hand_{side}"))
        thumb = at(box(28, 60, 28, 8, base_z=False), -sx * 62, -80, 14, rz=-sx * 20)
        parts[f"thumb_{side}"] = Solid(hang(thumb, d_wr), dark, **smooth, bind=Rigid(f"hand_{side}"))

        # Leg: hip, thigh, knee, shin, ankle, boot.
        hx = sx * HIP_X
        knee_y = HIP_Y - THIGH_L
        ank_y = knee_y - SHIN_L
        parts[f"hip_joint_{side}"] = Solid(at(bd.Sphere(LEG_JOINT_R, align=(bd.Align.CENTER,) * 3), hx, HIP_Y - 20, 0), black, **smooth, bind=Chain(("hips", f"thigh_{side}")))
        parts[f"thigh_{side}"] = Solid(seg(THIGH_R, THIGH_L - 2 * 50, hx, HIP_Y - 50), grey, **smooth, bind=Rigid(f"thigh_{side}"))
        parts[f"knee_joint_{side}"] = Solid(at(bd.Sphere(LEG_JOINT_R - 8, align=(bd.Align.CENTER,) * 3), hx, knee_y, 0), black, **smooth, bind=Chain((f"thigh_{side}", f"shin_{side}")))
        parts[f"knee_pad_{side}"] = Solid(at(box(120, 110, 50, 14), hx, knee_y + 5, LEG_JOINT_R - 20), grey, bind=Rigid(f"shin_{side}"))
        parts[f"shin_{side}"] = Solid(seg(SHIN_R, SHIN_L - 2 * 50, hx, knee_y - 50), grey, **smooth, bind=Rigid(f"shin_{side}"))
        parts[f"ankle_joint_{side}"] = Solid(vprism(12, SHIN_R + 6, 70, hx, ank_y - 20, 0), black, **smooth, bind=Chain((f"shin_{side}", f"foot_{side}")))
        boot = box(BOOT_W, BOOT_H, BOOT_L, 30, base_z=False)
        parts[f"boot_{side}"] = Solid(at(boot, hx, BOOT_H / 2, BOOT_L / 2 - 120), dark, shading="smooth", crease_deg=50.0, bind=Rigid(f"foot_{side}"))
        parts[f"boot_sole_{side}"] = Solid(at(box(BOOT_W + 14, 36, BOOT_L + 14, 10, base_z=False), hx, 18, BOOT_L / 2 - 120), black, bind=Rigid(f"foot_{side}"))
        parts[f"boot_tab_{side}"] = Solid(at(box(80, 70, 14, 4), hx, 120, BOOT_L / 2 - 120 + BOOT_L / 2 - 6), orange, bind=Rigid(f"foot_{side}"))
        parts[f"boot_tab2_{side}"] = Solid(at(box(14, 90, 70, 4), hx + sx * (BOOT_W / 2 + 2), 110, -60), orange, bind=Rigid(f"foot_{side}"))
    return parts


BONE_NAMES_CORE = ("root", "hips", "spine", "chest", "neck", "head", "backpack")
BONE_NAMES_SIDE = ("shoulder", "upper_arm", "forearm", "hand", "thigh", "shin", "foot")
MAX_BIND_MM = 480.0      # rigid shells are bound to a bone through their middle; the widest (chest hoses, lamps) lie ~400 mm out, a leaf bone counting as its head


def arm_point(sx: int, d: float) -> tuple[float, float, float]:
    """A point d mm down the arm from the shoulder joint (mm), the arm tilted out by ARM_SPLAY."""
    a = math.radians(ARM_SPLAY)
    return (sx * SHOULDER_X + sx * d * math.sin(a), SHOULDER_Y - SHOULDER_H / 2 - 20.0 - d * math.cos(a), 0.0)


def skeleton() -> Skeleton:
    """The shared crew skeleton (docs/crew_skeleton.md): at rest every bone has an identity rotation."""
    pack_z = PACK_Z0 - PACK_D / 2
    bones = [
        Bone("root", (0.0, 0.0, 0.0), (0.0, HIP_Y + 60.0, 0.0)),
        Bone("hips", (0.0, HIP_Y + 60.0, 0.0), (0.0, WAIST_Y, 0.0), "root"),
        Bone("spine", (0.0, WAIST_Y, 0.0), (0.0, 1250.0, 0.0), "hips"),
        Bone("chest", (0.0, 1250.0, 0.0), (0.0, 1640.0, 0.0), "spine"),
        Bone("neck", (0.0, 1640.0, 0.0), (0.0, 1740.0, 0.0), "chest"),
        Bone("head", (0.0, 1740.0, 0.0), (0.0, SUIT_H, 0.0), "neck"),
        Bone("backpack", (0.0, PACK_Y, pack_z), (0.0, PACK_Y - PACK_H / 2, pack_z), "chest"),
    ]
    for side, sx in (("L", -1), ("R", 1)):
        sh, el = arm_point(sx, 0.0), arm_point(sx, UPPER_ARM_L)
        wr, tip = arm_point(sx, UPPER_ARM_L + FOREARM_L), arm_point(sx, UPPER_ARM_L + FOREARM_L + 190.0)
        hx = sx * HIP_X
        knee, ank = (hx, HIP_Y - THIGH_L, 0.0), (hx, HIP_Y - THIGH_L - SHIN_L, 0.0)
        bones += [
            Bone(f"shoulder_{side}", (sx * 175.0, 1620.0, 0.0), sh, "chest"),
            Bone(f"upper_arm_{side}", sh, el, f"shoulder_{side}"),
            Bone(f"forearm_{side}", el, wr, f"upper_arm_{side}"),
            Bone(f"hand_{side}", wr, tip, f"forearm_{side}"),
            Bone(f"thigh_{side}", (hx, HIP_Y, 0.0), knee, "hips"),
            Bone(f"shin_{side}", knee, ank, f"thigh_{side}"),
            Bone(f"foot_{side}", ank, (hx, 70.0, BOOT_L / 2 - 120 + BOOT_L / 2 - 40), f"shin_{side}"),
        ]
    return Skeleton(bones)


def solids() -> tuple[list[Solid], dict]:
    grey, dark, orange, black = "interior_panel", "interior_dark", "control_interface", "trim_black"
    out: list[Solid] = []
    smooth = dict(shading="smooth")
    bone = "head"

    def S(shape: bd.Shape, role: str, **kw) -> Solid:
        return Solid(shape, role, bind=Rigid(bone), **kw)


    # Helmet: a smooth dome, a collar, a back crest and ribs.
    dome = at(bd.Sphere(DOME_R, align=(bd.Align.CENTER,) * 3), 0, DOME_Y, 0)
    out.append(S(dome, grey, **smooth))
    bone = "neck"
    out.append(S(vprism(16, COLLAR_R, COLLAR_H, 0, COLLAR_Y0, 0), dark, **smooth))
    bone = "head"
    out.append(S(at(box(150, 70, 140, 20), 0, 2015, -110, rx=-25), grey, **smooth))     # back crest / top ridge
    for x in (-62, 62):
        out.append(S(at(box(26, 56, 200, 8), x, 2012, -40, rx=-18), dark))                 # top ribs
    # Visor: a wide dark window, an ellipse bulging out of the dome, in a black frame.
    with bd.BuildPart() as v:
        with bd.BuildSketch():
            bd.Ellipse(VISOR_RX, VISOR_RY)
        bd.extrude(amount=95)
    visor = at(v.part, 0, VISOR_Y, VISOR_Z)
    with bd.BuildPart() as f:
        with bd.BuildSketch():
            bd.Ellipse(VISOR_RX + 22, VISOR_RY + 22)
        bd.extrude(amount=80)
    frame = at(f.part, 0, VISOR_Y, VISOR_Z - 12)
    out.append(S(frame, black, **smooth))
    out.append(S(visor, "glass", **smooth))
    # Lamps: two clusters at the visor's sides, two on the brow.
    for sx in (-1, 1):
        for dy in (-26, 26):
            out.append(S(at(box(LAMP, LAMP, LAMP, 6), sx * 215, VISOR_Y + 40 + dy, 105, ry=sx * 28), "lamp_work"))
        out.append(S(at(box(70, 36, 50, 8), sx * 120, 1990, 150, rx=-30), "lamp_work"))
        out.append(S(at(box(30, 60, 90, 6), sx * 218, VISOR_Y + 40, 85, ry=sx * 28), black))   # lamp housings (behind the lamps)

    # Neck and shoulders.
    bone = "neck"
    out.append(S(vprism(12, 175.0, 60, 0, 1640, 0), black))
    bone = "chest"
    torso = box(TORSO_W, TORSO_H, TORSO_D, 45, base_z=False)
    out.append(S(at(torso, 0, TORSO_Y, 0), grey, shading="smooth", crease_deg=50.0))
    bone = "spine"
    waist = box(WAIST_W, WAIST_H, WAIST_D, 40, base_z=False)
    out.append(S(at(waist, 0, WAIST_Y, 0), grey, shading="smooth", crease_deg=50.0))
    out.append(S(at(box(WAIST_W + 30, 36, WAIST_D + 30, 8, base_z=False), 0, WAIST_Y + WAIST_H / 2 + 6, 0), black))   # belt band
    bone = "chest"
    # Chest plate with its recess, and a neck yoke.
    out.append(S(at(box(420, 300, 40, 14), 0, 1480, TORSO_D / 2), grey))
    out.append(S(at(box(150, 90, 60, 14), 0, 1655, TORSO_D / 2 - 40), grey))
    out.append(S(at(box(110, 14, 8), 130, 1590, TORSO_D / 2 + 40), black))                # a vent
    for sx in (-1, 1):
        bone = "shoulder_L" if sx < 0 else "shoulder_R"
        shell = box(SHOULDER_W, SHOULDER_H, SHOULDER_D, 38, base_z=False)
        out.append(S(at(shell, sx * SHOULDER_X, SHOULDER_Y, 0), grey, shading="smooth", crease_deg=50.0))
        out.append(S(at(box(SHOULDER_W - 40, 30, SHOULDER_D - 40, 8, base_z=False), sx * (SHOULDER_X + 8), SHOULDER_Y - SHOULDER_H / 2 - 12, 0), black))   # armhole seal
        bone = "chest"
        # A neck hose from each shoulder up to the helmet.
        out.append(S(hose(sx * 235, 1700, TORSO_D / 2 - 40, sx * 240, 1840, 160), black))
        out.append(S(hose(sx * 235, 1700, TORSO_D / 2 - 40, sx * 195, 1640, 90), black))

    # Chest hoses: a pair low on the plate, each leaving an orange gland.
    for sx in (-1, 1):
        out.append(S(vprism(8, 38, 50, sx * 160, 1360, TORSO_D / 2 + 40, 0), orange))
        out.append(S(at(prism(8, 38, 40), sx * 160, 1360, TORSO_D / 2 + 20), orange))
        out.append(S(hose(sx * 160, 1360, TORSO_D / 2 + 55, sx * 300, 1290, TORSO_D / 2 + 60), black))
        out.append(S(hose(sx * 300, 1290, TORSO_D / 2 + 60, sx * 120, 1240, TORSO_D / 2 + 50), black))
    out.append(S(hose(-60, 1360, TORSO_D / 2 + 60, 60, 1360, TORSO_D / 2 + 60), black))
    # Orange tabs: at the shoulders' collar and the waist.
    for sx in (-1, 1):
        bone = "chest"
        out.append(S(at(box(36, 70, 14, 4), sx * 175, 1665, TORSO_D / 2 + 4, rz=sx * 25), orange))
        bone = "spine"
        out.append(S(at(box(40, 80, 14, 4), sx * 105, WAIST_Y + 80, WAIST_D / 2 + 4, rz=-sx * 30), orange))
    bone = "spine"
    out.append(S(at(box(60, 24, 12, 4), 0, WAIST_Y + 100, WAIST_D / 2 + 4), orange))

    # Backpack.
    bone = "backpack"
    pack_z = PACK_Z0 - PACK_D / 2
    pack = box(PACK_W, PACK_H, PACK_D, 32, base_z=False)
    out.append(S(at(pack, 0, PACK_Y, pack_z), grey, shading="smooth", crease_deg=50.0))
    back_z = PACK_Z0 - PACK_D
    for sx in (-1, 1):
        out.append(S(at(box(62, PACK_H - 20, PACK_D + 16, 10, base_z=False), sx * 135, PACK_Y + 10, pack_z), orange))    # upright straps over the top
        out.append(S(at(box(110, 170, 20, 8), sx * 100, PACK_Y - 140, back_z - 6), orange))                          # lower plates
    out.append(S(at(box(150, 150, 20, 6), 0, PACK_Y + 100, back_z - 6), dark))                                         # centre panel
    out.append(S(at(box(18, 80, 14, 4), 220, PACK_Y, pack_z + 40), "lamp_work"))                                        # side gauge window (kept small)
    # Hoses from the pack to the torso sides.
    bone = "chest"
    for sx in (-1, 1):
        out.append(S(hose(sx * 190, PACK_Y - 130, PACK_Z0 - 40, sx * 300, 1290, TORSO_D / 2 + 60), black))
    bone = "backpack"
    # Nozzles: two flared cones pointing down, on the pack's underside.
    nozzles = []
    pack_bottom = PACK_Y - PACK_H / 2
    for sx in (-1, 1):
        cone = bd.Cone(NOZZLE_R * 1.25, NOZZLE_R * 0.9, NOZZLE_H, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MAX))   # axis +Z, top at origin
        cone = at(cone, rx=-90.0)                                                                 # axis now down (-Y), top at the origin
        cone = at(cone, rx=NOZZLE_TILT)
        cone = at(cone, sx * NOZZLE_X, pack_bottom + 12, pack_z - 20)
        nozzles.append(cone)
        out.append(S(cone, black, **smooth))
        out.append(S(at(vprism(10, NOZZLE_R * 1.1, 28, sx * NOZZLE_X, pack_bottom - 4, pack_z - 20), 0, 0, 0), dark))

    # Anchors, in metres: position and the direction the number faces (yaw about Y).
    anchors = {
        "NumberChest": ((0.0, 1.485, TORSO_D / 2 / 1000 + 0.04), 0.0),
        "NumberShoulderL": ((-(SHOULDER_X + SHOULDER_W / 2) / 1000, 1.67, 0.0), -90.0),
        "NumberShoulderR": (((SHOULDER_X + SHOULDER_W / 2) / 1000, 1.67, 0.0), 90.0),
        "NumberHelmetBack": ((0.0, 1.87, -DOME_R / 1000), 180.0),
    }
    limbs = limb_parts()
    fig = {"limbs": limbs, "nozzles": nozzles, "pack": pack, "pack_bottom": pack_bottom}
    return out, {"anchors": anchors, **fig}


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts, info = solids()

    # Checks, on the shapes.
    top = max(s.shape.bounding_box().max.Y for s in parts)
    expect(abs(top - SUIT_H) <= HELMET_TOL, f"the helmet's top is at {top:.0f} mm; the suit stands about {SUIT_H:.0f}")
    pk = bbox_mm(at(info["pack"], 0, PACK_Y, PACK_Z0 - PACK_D / 2))
    expect(pk[1][0] - pk[0][0] <= TORSO_W - 60, f"the backpack is {pk[1][0] - pk[0][0]:.0f} mm wide; the torso is {TORSO_W:.0f}")
    expect(pk[0][0] >= -TORSO_W / 2 and pk[1][0] <= TORSO_W / 2, "the backpack lies inside the torso's width")
    for n in info["nozzles"]:
        lo, hi = bbox_mm(n)
        expect(hi[1] - lo[1] > hi[0] - lo[0] and hi[1] - lo[1] > 100, "a nozzle is taller than it is wide (it points along Y)")
        expect(lo[1] < info["pack_bottom"] - NOZZLE_H / 2, f"a nozzle reaches only {lo[1]:.0f} mm; it hangs below the pack ({info['pack_bottom']:.0f})")
        expect(hi[1] > lo[1] and n.center().Y < info["pack_bottom"] + 20, "a nozzle's mass is below the pack's underside")
        expect(abs(n.center().X) < PACK_W / 2, "a nozzle sits within the pack's width")
    lo = min(s.shape.bounding_box().min.Y for s in parts)
    expect(lo > 600.0, f"the upper body reaches down to {lo:.0f} mm; the limbs live in their own GLB")
    limbs: dict[str, Solid] = info["limbs"]
    for s in list(parts) + list(limbs.values()):
        expect(s.shape.volume > 0, "a solid has no volume")
    allp = list(parts) + list(limbs.values())
    floor = min(s.shape.bounding_box().min.Y for s in allp)
    expect(abs(floor) < 1.0, f"the boots' soles are at {floor:.1f} mm; the feet stand on Y=0")
    top = max(s.shape.bounding_box().max.Y for s in allp)
    expect(abs(top - SUIT_H) <= HELMET_TOL, f"the suit is {top:.0f} mm tall; about {SUIT_H:.0f} expected")
    xlo = min(s.shape.bounding_box().min.X for s in allp)
    xhi = max(s.shape.bounding_box().max.X for s in allp)
    expect(abs(xlo + xhi) < 20.0, f"the suit is centred on X (extent {xlo:.0f} to {xhi:.0f})")
    expect(1000.0 < xhi - xlo < 1400.0, f"the suit is {xhi - xlo:.0f} mm wide across the arms; the turnaround shows about 1.2 m")
    for n in ("shoulder", "elbow", "wrist", "hip", "knee", "ankle"):
        for sd in "LR":
            expect(f"{n}_joint_{sd}" in limbs and limbs[f"{n}_joint_{sd}"].role == "trim_black", f"{n} joint {sd} is a separate black cover")
    for sd in "LR":
        expect(limbs[f"band_{sd}"].role == "crew_band_1", "the upper-arm band is in the crew_band_1 surface")
        expect(limbs[f"boot_{sd}"].shape.bounding_box().min.Y > -1.0, "a boot does not sink below the floor")
        hand = limbs[f"fingers_{sd}"].shape.bounding_box()
        expect(abs(hand.center().X) > SHOULDER_X, "a hand hangs outboard of the shoulder joint (arms slightly away from the body)")
        expect(abs(hand.center().X) < SHOULDER_X + 250, "the arms hang only slightly away from the body")
    expect(abs(limbs["boot_L"].shape.center().X + limbs["boot_R"].shape.center().X) < 1.0, "the boots are mirrored")

    skel = skeleton()
    expect_bone_count(skel, SLUG)
    expect(set(skel.names()) == set(BONE_NAMES_CORE) | {f"{n}_{sd}" for sd in "LR" for n in BONE_NAMES_SIDE}, "the crew skeleton's bones")
    for s_ in allp:
        expect(s_.bind is not None, f"a {s_.role} solid is unbound")
    expect(skel.bone("hand_L").head[0] < 0 < skel.bone("hand_R").head[0], "the left hand is on -X")
    kw = dict(smooth_tol_mm=0.4, smooth_ang=0.6)
    static_pos = np.concatenate([sf[1] for sf in surfaces(allp, smooth_tol_mm=0.4, smooth_ang=0.6)]) * 1000.0
    rep = export_solids_glb(allp, d / f"{SLUG}.glb", "HardSuit", skeleton=skel, **kw)
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(rep["triangles"] < 15000, f"{rep['triangles']} triangles; the budget is 15,000")
    glo, ghi = rep["bbox_m"]

    s = Scene("HardSuit")
    s.node("Body", instance=rep["glb"])
    for name, (pos, yaw) in info["anchors"].items():
        s.node(name, type_="Marker3D", props={"transform": Xform(basis=rot_y(yaw), origin=pos)})
    s.write(d / f"{SLUG}.tscn")

    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    note(review / ".gdignore")
    cams = [
        {"name": "concept_turnaround", "pos": [1.5, 1.8, 2.5], "look_at": [0.0, 1.45, -0.05], "fov": 38.0},
        {"name": "concept_helmet_backpack", "pos": [-1.5, 1.85, -1.8], "look_at": [0.0, 1.5, -0.1], "fov": 38.0},
        {"name": "front", "pos": [0.0, 1.5, 4.0], "look_at": [0.0, 1.5, 0.0], "ortho": 1.4},
        {"name": "profile_right", "pos": [4.0, 1.5, 0.0], "look_at": [0.0, 1.5, 0.0], "ortho": 1.4},
        {"name": "back", "pos": [0.0, 1.5, -4.0], "look_at": [0.0, 1.5, 0.0], "ortho": 1.4},
    ]
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / "cameras.json")

    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "Hard suit, whole body: domed helmet with a dark visor and lamps, rounded "
                   "torso with chest hoses and orange tabs, shoulder shells, backpack with orange straps and two downward nozzles, thick rigid arms and legs with black rubberised joint "
                   "covers, gloved hands, heavy boots with orange tabs and an upper-arm band per arm in its own crew_band_1 surface. About 2.1 m tall, "
                   "arms slightly away from the body. Skinned to the shared crew skeleton (docs/crew_skeleton.md): rigid segments, blended black joint covers.",
        "tags": ["suit", "hard suit", "equipment", "diver", "helmet", "backpack", "worn"],
        "scene": res(d / f"{SLUG}.tscn"),
        "anchors": {"NumberChest": "Marker3D, number plate on the chest, faces +Z",
                    "NumberShoulderL": "Marker3D on the left shoulder shell, faces -X",
                    "NumberShoulderR": "Marker3D on the right shoulder shell, faces +X",
                    "NumberHelmetBack": "Marker3D on the back of the helmet, faces -Z"},
        "mount": "worn: feet on Y=0, centred on X/Z at the origin, front toward +Z",
        "frame": "feet on Y=0, centred, front toward +Z",
        "bounds_m": {"min": [round(c, 3) for c in glo], "max": [round(c, 3) for c in ghi]},
        "triangles": rep["triangles"],
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": rep["triangles"]}
