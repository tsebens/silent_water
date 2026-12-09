"""Roof tank, starboard (written from the template lump `body_6` and render-style image 4; #2262).

The capsule-shaped tank lying fore and aft on the roof's shoulder near the bow. Only its upper part stands proud of
the hull in the template. Sub frame, metres. The port tank is this one mirrored.
"""
import build123d as bd

from _shapes import LOW

NAME = "roof_tank"
LUMP = "body_6"
MIRROR = True
KEEP: dict = {}

# name: (first guess, low, high, snap step)
PARAMS = {
    "x":       (0.78, 0.60, 0.95, 0.01),
    "y":       (1.80, 1.55, 1.95, 0.01),
    "front_z": (-2.30, -2.50, -2.00, 0.01),
    "length":  (1.00, 0.50, 1.30, 0.01),      # between the centres of the two rounded ends
    "radius":  (0.20, 0.08, 0.32, 0.005),
}


def build(p: dict) -> dict[str, bd.Shape]:
    body = bd.Cylinder(p["radius"], p["length"], align=LOW) + bd.Sphere(p["radius"]) + bd.Pos(0, 0, p["length"]) * bd.Sphere(p["radius"])
    return {"Tank": bd.Pos(p["x"], p["y"], p["front_z"]) * body}
