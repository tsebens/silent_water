"""Roof rail, starboard (written from the template lump `body_8` and render-style image 4; #2262).

A flat bar lying fore and aft on the roof beside the hatch. Sub frame, metres. The port rail is this one mirrored.
"""
import build123d as bd

from _shapes import slab

NAME = "roof_rail"
LUMP = "body_8"
MIRROR = True
KEEP: dict = {}
BURIED_Y = 1.65

# name: (first guess, low, high, snap step)
PARAMS = {
    "x":          (0.76, 0.60, 0.90, 0.01),
    "half_width": (0.18, 0.05, 0.30, 0.01),
    "top":        (1.98, 1.85, 2.05, 0.01),
    "front_z":    (-1.06, -1.20, -0.80, 0.01),
    "length":     (1.24, 0.80, 1.40, 0.01),
}


def build(p: dict) -> dict[str, bd.Shape]:
    return {"Rail": slab(p["x"] - p["half_width"], p["x"] + p["half_width"], BURIED_Y, p["top"], p["front_z"], p["front_z"] + p["length"])}
