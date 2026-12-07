"""Dive suit boot (written from the colour-split target `boot` and the concept turnaround; #2266).

The starboard boot; the port one is its mirror image. A foot with rounded corners and an ankle shaft rising from its
heel end. Crew frame, metres: feet on Y = 0, front +Z, left -X. Rides on the `foot` bone.
"""
import build123d as bd

NAME = "boot"
LUMP = "boot"
MIRROR = True
BONE = "foot"
MATERIALS = {"Foot": "dark", "Shaft": "dark"}

# name: (first guess, low, high, snap step)
PARAMS = {
    "x":         (0.108, 0.09, 0.13, 0.005),
    "heel_z":    (-0.06, -0.09, -0.03, 0.005),
    "toe_z":     (0.225, 0.18, 0.26, 0.005),
    "foot_w":    (0.115, 0.08, 0.14, 0.005),
    "foot_h":    (0.090, 0.06, 0.12, 0.005),
    "shaft_z":   (0.010, -0.02, 0.04, 0.005),
    "shaft_r":   (0.060, 0.04, 0.08, 0.005),
    "shaft_top": (0.250, 0.20, 0.30, 0.005),
}


def build(p: dict) -> dict[str, bd.Shape]:
    length = p["toe_z"] - p["heel_z"]
    foot = bd.extrude(bd.Pos(p["x"], 0, (p["toe_z"] + p["heel_z"]) / 2) * bd.Rot(-90, 0, 0) * bd.RectangleRounded(p["foot_w"], length, 0.4 * p["foot_w"]), p["foot_h"])
    shaft = bd.extrude(bd.Pos(p["x"], p["foot_h"] - 0.02, p["shaft_z"]) * bd.Rot(-90, 0, 0) * bd.Circle(p["shaft_r"]), p["shaft_top"] - p["foot_h"] + 0.02)
    return {"Foot": foot, "Shaft": shaft}
