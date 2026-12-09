"""Bow blister, starboard (written from the template lump `body_11` and render-style image 4; #2262).

A small rounded housing low on the bow beside the dome, most likely a work-light fairing. An egg shape, longer fore
and aft. Sub frame, metres. The port one is this one mirrored.
"""
import build123d as bd

NAME = "bow_blister"
LUMP = "body_11"
MIRROR = True
KEEP: dict = {}

# name: (first guess, low, high, snap step)
PARAMS = {
    "x":           (1.08, 0.90, 1.25, 0.01),
    "y":           (-0.89, -1.05, -0.70, 0.01),
    "z":           (-2.79, -3.00, -2.55, 0.01),
    "half_width":  (0.20, 0.06, 0.35, 0.01),
    "half_height": (0.20, 0.06, 0.35, 0.01),
    "half_length": (0.31, 0.10, 0.45, 0.01),
}


def build(p: dict) -> dict[str, bd.Shape]:
    egg = bd.scale(bd.Sphere(1.0), by=(p["half_width"], p["half_height"], p["half_length"]))
    return {"Blister": bd.Pos(p["x"], p["y"], p["z"]) * egg}
