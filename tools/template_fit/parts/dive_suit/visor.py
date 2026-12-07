"""Dive suit visor (written from the colour-split target `visor` and the concept turnaround; #2266).

A glass bubble on the front of the helmet. Crew frame, metres: feet on Y = 0, front +Z, left -X. Rides on the
`head` bone.
"""
import build123d as bd

NAME = "visor"
LUMP = "visor"
BONE = "head"
MATERIALS = {"Glass": "glass"}

# name: (first guess, low, high, snap step)
PARAMS = {
    "y":       (1.755, 1.70, 1.80, 0.005),     # the bubble's centre
    "z":       (0.195, 0.14, 0.24, 0.005),
    "half_w":  (0.135, 0.10, 0.16, 0.005),     # its half sizes: across, up, fore and aft
    "half_h":  (0.110, 0.08, 0.14, 0.005),
    "half_d":  (0.080, 0.04, 0.12, 0.005),
}


def build(p: dict) -> dict[str, bd.Shape]:
    return {"Glass": bd.Pos(0, p["y"], p["z"]) * bd.scale(bd.Sphere(1.0), by=(p["half_w"], p["half_h"], p["half_d"]))}
