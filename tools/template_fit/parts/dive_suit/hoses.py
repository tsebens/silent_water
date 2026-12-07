"""Dive suit hoses and rings (written from the colour-split target `hoses` and the concept turnaround; #2266).

Everything the colour-coded art painted white: the collar ring the helmet locks onto, the belt, the chest unit on
the front of the torso, and a hose each side running from the foot of the backpack round the waist to the chest unit.
Crew frame, metres: feet on Y = 0, front +Z, left -X. The collar, chest unit and hoses ride on `chest`, the belt on
`spine`.
"""
import build123d as bd

NAME = "hoses"
LUMP = "hoses"
BONE = {"Collar": "chest", "ChestUnit": "chest", "HoseStarboard": "chest", "HosePort": "chest", "Belt": "spine"}
MATERIALS = {"Collar": "trim", "Belt": "dark", "ChestUnit": "dark", "HoseStarboard": "dark", "HosePort": "dark"}
GRID_STEP = 2

RING_WALL = 0.05                                   # how far a ring reaches in under the parts it wraps

# name: (first guess, low, high, snap step)
PARAMS = {
    "collar_y":    (1.66, 1.62, 1.70, 0.005),     # collar ring: centre, half sizes across and fore-aft, height, forward tilt
    "collar_z":    (0.03, -0.02, 0.08, 0.005),
    "collar_rx":   (0.20, 0.16, 0.23, 0.005),
    "collar_rz":   (0.21, 0.17, 0.25, 0.005),
    "collar_h":    (0.08, 0.04, 0.12, 0.005),
    "collar_tilt": (10.0, 0.0, 25.0, 1.0),
    "belt_y":      (1.05, 1.02, 1.09, 0.005),     # belt: the same, without the tilt
    "belt_z":      (0.075, 0.04, 0.11, 0.005),
    "belt_rx":     (0.175, 0.14, 0.21, 0.005),
    "belt_rz":     (0.130, 0.10, 0.17, 0.005),
    "belt_h":      (0.08, 0.04, 0.12, 0.005),
    "unit_w":      (0.30, 0.16, 0.44, 0.01),      # chest unit: width, bottom, top, back face, front face
    "unit_y0":     (1.10, 1.06, 1.16, 0.01),
    "unit_y1":     (1.33, 1.26, 1.38, 0.01),
    "unit_z0":     (0.10, 0.06, 0.16, 0.01),
    "unit_z1":     (0.25, 0.20, 0.28, 0.005),
    "hose_r":      (0.030, 0.020, 0.045, 0.0025),
    "hose_side_x": (0.225, 0.19, 0.26, 0.005),    # the hose's outermost point, at the side of the waist
    "hose_side_y": (1.12, 1.08, 1.18, 0.005),
}


def ring(rx: float, rz: float, h: float) -> bd.Shape:
    band = bd.Ellipse(rx, rz) - bd.Ellipse(rx - RING_WALL, rz - RING_WALL)
    return bd.extrude(bd.Rot(-90, 0, 0) * band, h / 2, both=True)


def build(p: dict) -> dict[str, bd.Shape]:
    collar = bd.Pos(0, p["collar_y"], p["collar_z"]) * bd.Rot(p["collar_tilt"], 0, 0) * ring(p["collar_rx"], p["collar_rz"], p["collar_h"])
    belt = bd.Pos(0, p["belt_y"], p["belt_z"]) * ring(p["belt_rx"], p["belt_rz"], p["belt_h"])
    unit = bd.Pos(0, (p["unit_y0"] + p["unit_y1"]) / 2, (p["unit_z0"] + p["unit_z1"]) / 2) * bd.Box(p["unit_w"], p["unit_y1"] - p["unit_y0"], p["unit_z1"] - p["unit_z0"])
    unit = bd.fillet(unit.edges(), 0.02)
    mid_y = (p["unit_y0"] + p["unit_y1"]) / 2
    path = bd.Spline((0.06, 1.30, -0.19), (0.16, 1.22, -0.12), (p["hose_side_x"], p["hose_side_y"], 0.0), (p["unit_w"] / 2 - 0.02, mid_y, p["unit_z0"] + 0.03))
    hose = bd.sweep(bd.Plane(origin=path @ 0, z_dir=path % 0) * bd.Circle(p["hose_r"]), path)
    return {"Collar": collar, "Belt": belt, "ChestUnit": unit, "HoseStarboard": hose, "HosePort": bd.mirror(hose, bd.Plane.YZ)}
