"""Dive suit hand (written from the colour-split target `hand` and the concept turnaround; #2266).

The starboard glove as one mitt; the port one is its mirror image. Fingers are not modelled. Crew frame, metres:
feet on Y = 0, front +Z, left -X. Rides on the `hand` bone.
"""
import build123d as bd

NAME = "hand"
LUMP = "hand"
MIRROR = True
BONE = "hand"
MATERIALS = {"Mitt": "dark"}

# name: (first guess, low, high, snap step)
PARAMS = {
    "x":       (0.317, 0.28, 0.35, 0.005),
    "y":       (0.885, 0.84, 0.93, 0.005),
    "z":       (0.108, 0.07, 0.14, 0.005),
    "half_w":  (0.050, 0.03, 0.07, 0.005),     # half sizes: across, up, fore and aft
    "half_h":  (0.115, 0.08, 0.14, 0.005),
    "half_d":  (0.070, 0.04, 0.09, 0.005),
}


def build(p: dict) -> dict[str, bd.Shape]:
    return {"Mitt": bd.Pos(p["x"], p["y"], p["z"]) * bd.scale(bd.Sphere(1.0), by=(p["half_w"], p["half_h"], p["half_d"]))}
