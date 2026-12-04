"""hard_suit: the upper body of the one-atmosphere hard suit (equipment). Concept #1908, arc #1911.

A domed helmet with a wide dark visor and lamps, a rounded rigid torso with chest hoses and orange tabs, shoulder shells, and a
backpack with orange straps and two downward nozzles. Limbs, hands, boots and the upper-arm bands are the next arc, so the
scene stops at the waist. Anchors (Marker3D) mark the crew number: chest, both shoulders and the helmet's back.

Frame (mm): feet on Y=0 (the suit stands about 2.1 m tall), centred on X and Z, front toward +Z. The torso's mid-plane is Z=0.
"""
import json
import math

import numpy as np
import build123d as bd

from cadkit.solids import Solid, at, bbox_mm, box, expect, export_solids_glb, prism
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


def solids() -> tuple[list[Solid], dict]:
    grey, dark, orange, black = "interior_panel", "interior_dark", "control_interface", "trim_black"
    out: list[Solid] = []
    smooth = dict(shading="smooth")

    # Helmet: a smooth dome, a collar, a back crest and ribs.
    dome = at(bd.Sphere(DOME_R, align=(bd.Align.CENTER,) * 3), 0, DOME_Y, 0)
    out.append(Solid(dome, grey, **smooth))
    out.append(Solid(vprism(16, COLLAR_R, COLLAR_H, 0, COLLAR_Y0, 0), dark, **smooth))
    out.append(Solid(at(box(150, 70, 140, 20), 0, 2015, -110, rx=-25), grey, **smooth))     # back crest / top ridge
    for x in (-62, 62):
        out.append(Solid(at(box(26, 56, 200, 8), x, 2012, -40, rx=-18), dark))                 # top ribs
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
    out.append(Solid(frame, black, **smooth))
    out.append(Solid(visor, "glass", **smooth))
    # Lamps: two clusters at the visor's sides, two on the brow.
    for sx in (-1, 1):
        for dy in (-26, 26):
            out.append(Solid(at(box(LAMP, LAMP, LAMP, 6), sx * 215, VISOR_Y + 40 + dy, 105, ry=sx * 28), "lamp_work"))
        out.append(Solid(at(box(70, 36, 50, 8), sx * 120, 1990, 150, rx=-30), "lamp_work"))
        out.append(Solid(at(box(30, 60, 90, 6), sx * 218, VISOR_Y + 40, 85, ry=sx * 28), black))   # lamp housings (behind the lamps)

    # Neck and shoulders.
    out.append(Solid(vprism(12, 175.0, 60, 0, 1640, 0), black))
    torso = box(TORSO_W, TORSO_H, TORSO_D, 45, base_z=False)
    out.append(Solid(at(torso, 0, TORSO_Y, 0), grey, shading="smooth", crease_deg=50.0))
    waist = box(WAIST_W, WAIST_H, WAIST_D, 40, base_z=False)
    out.append(Solid(at(waist, 0, WAIST_Y, 0), grey, shading="smooth", crease_deg=50.0))
    out.append(Solid(at(box(WAIST_W + 30, 36, WAIST_D + 30, 8, base_z=False), 0, WAIST_Y + WAIST_H / 2 + 6, 0), black))   # belt band
    # Chest plate with its recess, and a neck yoke.
    out.append(Solid(at(box(420, 300, 40, 14), 0, 1480, TORSO_D / 2), grey))
    out.append(Solid(at(box(150, 90, 60, 14), 0, 1655, TORSO_D / 2 - 40), grey))
    out.append(Solid(at(box(110, 14, 8), 130, 1590, TORSO_D / 2 + 40), black))                # a vent
    for sx in (-1, 1):
        shell = box(SHOULDER_W, SHOULDER_H, SHOULDER_D, 38, base_z=False)
        out.append(Solid(at(shell, sx * SHOULDER_X, SHOULDER_Y, 0), grey, shading="smooth", crease_deg=50.0))
        out.append(Solid(at(box(SHOULDER_W - 40, 30, SHOULDER_D - 40, 8, base_z=False), sx * (SHOULDER_X + 8), SHOULDER_Y - SHOULDER_H / 2 - 12, 0), black))   # armhole seal
        # A neck hose from each shoulder up to the helmet.
        out.append(Solid(hose(sx * 235, 1700, TORSO_D / 2 - 40, sx * 240, 1840, 160), black))
        out.append(Solid(hose(sx * 235, 1700, TORSO_D / 2 - 40, sx * 195, 1640, 90), black))

    # Chest hoses: a pair low on the plate, each leaving an orange gland.
    for sx in (-1, 1):
        out.append(Solid(vprism(8, 38, 50, sx * 160, 1360, TORSO_D / 2 + 40, 0), orange))
        out.append(Solid(at(prism(8, 38, 40), sx * 160, 1360, TORSO_D / 2 + 20), orange))
        out.append(Solid(hose(sx * 160, 1360, TORSO_D / 2 + 55, sx * 300, 1290, TORSO_D / 2 + 60), black))
        out.append(Solid(hose(sx * 300, 1290, TORSO_D / 2 + 60, sx * 120, 1240, TORSO_D / 2 + 50), black))
    out.append(Solid(hose(-60, 1360, TORSO_D / 2 + 60, 60, 1360, TORSO_D / 2 + 60), black))
    # Orange tabs: at the shoulders' collar and the waist.
    for sx in (-1, 1):
        out.append(Solid(at(box(36, 70, 14, 4), sx * 175, 1665, TORSO_D / 2 + 4, rz=sx * 25), orange))
        out.append(Solid(at(box(40, 80, 14, 4), sx * 105, WAIST_Y + 80, WAIST_D / 2 + 4, rz=-sx * 30), orange))
    out.append(Solid(at(box(60, 24, 12, 4), 0, WAIST_Y + 100, WAIST_D / 2 + 4), orange))

    # Backpack.
    pack_z = PACK_Z0 - PACK_D / 2
    pack = box(PACK_W, PACK_H, PACK_D, 32, base_z=False)
    out.append(Solid(at(pack, 0, PACK_Y, pack_z), grey, shading="smooth", crease_deg=50.0))
    back_z = PACK_Z0 - PACK_D
    for sx in (-1, 1):
        out.append(Solid(at(box(62, PACK_H - 20, PACK_D + 16, 10, base_z=False), sx * 135, PACK_Y + 10, pack_z), orange))    # upright straps over the top
        out.append(Solid(at(box(110, 170, 20, 8), sx * 100, PACK_Y - 140, back_z - 6), orange))                          # lower plates
    out.append(Solid(at(box(150, 150, 20, 6), 0, PACK_Y + 100, back_z - 6), dark))                                         # centre panel
    out.append(Solid(at(box(18, 80, 14, 4), 220, PACK_Y, pack_z + 40), "lamp_work"))                                        # side gauge window (kept small)
    # Hoses from the pack to the torso sides.
    for sx in (-1, 1):
        out.append(Solid(hose(sx * 190, PACK_Y - 130, PACK_Z0 - 40, sx * 300, 1290, TORSO_D / 2 + 60), black))
    # Nozzles: two flared cones pointing down, on the pack's underside.
    nozzles = []
    pack_bottom = PACK_Y - PACK_H / 2
    for sx in (-1, 1):
        cone = bd.Cone(NOZZLE_R * 1.25, NOZZLE_R * 0.9, NOZZLE_H, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MAX))   # axis +Z, top at origin
        cone = at(cone, rx=-90.0)                                                                 # axis now down (-Y), top at the origin
        cone = at(cone, rx=NOZZLE_TILT)
        cone = at(cone, sx * NOZZLE_X, pack_bottom + 12, pack_z - 20)
        nozzles.append(cone)
        out.append(Solid(cone, black, **smooth))
        out.append(Solid(at(vprism(10, NOZZLE_R * 1.1, 28, sx * NOZZLE_X, pack_bottom - 4, pack_z - 20), 0, 0, 0), dark))

    # Anchors, in metres: position and the direction the number faces (yaw about Y).
    anchors = {
        "NumberChest": ((0.0, 1.485, TORSO_D / 2 / 1000 + 0.04), 0.0),
        "NumberShoulderL": ((-(SHOULDER_X + SHOULDER_W / 2) / 1000, 1.67, 0.0), -90.0),
        "NumberShoulderR": (((SHOULDER_X + SHOULDER_W / 2) / 1000, 1.67, 0.0), 90.0),
        "NumberHelmetBack": ((0.0, 1.87, -DOME_R / 1000), 180.0),
    }
    fig = {"nozzles": nozzles, "pack": pack, "pack_bottom": pack_bottom}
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
    expect(lo > 600.0, f"the upper body reaches down to {lo:.0f} mm; the limbs arc owns the rest")
    for s in parts:
        expect(s.shape.volume > 0, "a solid has no volume")

    rep = export_solids_glb(parts, d / f"{SLUG}_body.glb", "HardSuitBody", smooth_tol_mm=0.4, smooth_ang=0.6)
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
        "summary": "Hard suit, upper body only (limbs, hands and boots are the next arc): domed helmet with a dark visor and lamps, rounded "
                   "torso with chest hoses and orange tabs, shoulder shells, backpack with orange straps and two downward nozzles. About 2.1 m "
                   "tall from the floor frame; the waist is at about 0.93 m.",
        "tags": ["suit", "hard suit", "equipment", "diver", "helmet", "backpack", "worn"],
        "scene": res(d / f"{SLUG}.tscn"),
        "anchors": {"NumberChest": "Marker3D, number plate on the chest, faces +Z",
                    "NumberShoulderL": "Marker3D on the left shoulder shell, faces -X",
                    "NumberShoulderR": "Marker3D on the right shoulder shell, faces +X",
                    "NumberHelmetBack": "Marker3D on the back of the helmet, faces -Z"},
        "mount": "worn: feet on Y=0, centred on X/Z at the origin, front toward +Z; not yet modelled below the waist",
        "frame": "feet on Y=0 (not yet modelled below the waist), centred, front toward +Z",
        "bounds_m": {"min": [round(c, 3) for c in glo], "max": [round(c, 3) for c in ghi]},
        "triangles": rep["triangles"],
    })
    return {"slug": SLUG, "triangles": rep["triangles"]}
