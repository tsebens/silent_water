"""Side thruster pod, starboard (written from the template lump `body_2` and render-style image 4; #2262).

A rounded housing lying along the hull's flank with its nose tapered in toward the hull, a short neck, and a round
nozzle with an open bore, pointing aft. Sub frame, metres: bow -Z, +X starboard, Y up. The port pod is this one mirrored.
The housing's inboard face is buried in the hull, so its position is set here and not fitted.
"""
import math

import build123d as bd

NAME = "thruster_pod"
MATERIALS = {"Neck": "dark", "Nozzle": "dark"}          # a solid not named here is body paint (finishes.json)
MIRROR = True
LUMP = "body_2"
KEEP = {"y_min": 0.27}          # the lump's lower blob is hull trim, not pod: left out of the target
INBOARD_X = 1.55                # buried in the hull
BORE_WALL, BORE_DEPTH = 0.04, 0.25

# name: (first guess, low, high, snap step)
PARAMS = {
    "outboard_x":    (2.15, 2.00, 2.30, 0.01),
    "mid_y":         (0.72, 0.55, 0.90, 0.01),
    "height":        (0.86, 0.60, 1.10, 0.01),
    "front_z":       (-1.20, -1.40, -1.00, 0.01),
    "length":        (1.36, 1.00, 1.70, 0.01),
    "corner_r":      (0.12, 0.03, 0.15, 0.01),
    "nose_taper":    (0.30, 0.02, 0.60, 0.01),    # how far back the nose's slanted face runs
    "nose_depth":    (0.30, 0.02, 0.50, 0.01),    # how far in toward the hull it cuts
    "neck_r":        (0.27, 0.15, 0.40, 0.005),
    "neck_len":      (0.12, 0.02, 0.30, 0.01),
    "nozzle_r":      (0.33, 0.20, 0.45, 0.005),
    "nozzle_len":    (0.42, 0.20, 0.70, 0.01),
    "nozzle_x":      (1.81, 1.65, 1.95, 0.01),
    "nozzle_y":      (0.69, 0.55, 0.90, 0.01),
}


def check(p: dict) -> bool:
    return p["neck_r"] <= p["nozzle_r"] - 0.02          # a neck is narrower than what it carries


def build(p: dict) -> dict[str, bd.Shape]:
    width = p["outboard_x"] - INBOARD_X
    radius = min(p["corner_r"], width / 2 - 0.005, p["height"] / 2 - 0.005)
    section = bd.RectangleRounded(width, p["height"], radius)
    housing = bd.Pos(INBOARD_X + width / 2, p["mid_y"], p["front_z"]) * bd.extrude(section, p["length"])
    # The nose: a slanted face from (outboard - depth, front) to (outboard, front + taper), cut with a turned block.
    angle = math.degrees(math.atan2(p["nose_depth"], p["nose_taper"]))
    block = bd.Box(2.0, 3.0, 2.0, align=(bd.Align.MIN, bd.Align.CENTER, bd.Align.MAX))
    wedge = bd.Pos(p["outboard_x"] - p["nose_depth"], p["mid_y"], p["front_z"]) * bd.Rot(0, -angle, 0) * block
    housing = housing - wedge
    aft = p["front_z"] + p["length"]
    neck = bd.Pos(p["nozzle_x"], p["nozzle_y"], aft - 0.02) * bd.Cylinder(
        p["neck_r"], p["neck_len"] + 0.04, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN))
    z0 = aft + p["neck_len"]
    low = (bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)
    bore_depth = min(BORE_DEPTH, p["nozzle_len"] - 0.02)
    nozzle = bd.Pos(p["nozzle_x"], p["nozzle_y"], z0) * bd.Cylinder(p["nozzle_r"], p["nozzle_len"], align=low)
    nozzle = nozzle - bd.Pos(p["nozzle_x"], p["nozzle_y"], z0 + p["nozzle_len"] - bore_depth) * bd.Cylinder(
        p["nozzle_r"] - BORE_WALL, bore_depth + 0.01, align=low)
    return {"Housing": housing, "Neck": neck, "Nozzle": nozzle}
