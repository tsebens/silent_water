"""Stern duct shroud (written from the template lump `body_3` and render-style image 4; #2262).

A plain round ring on the centreline at the stern, open fore and aft. The template's ring is about 13% wider than it
is tall and has its top missing where the roof slab crosses it; the art shows a round shroud, so this is a true
circle and a full ring. Sub frame, metres: bow -Z, +X starboard, Y up.
"""
import build123d as bd

NAME = "stern_duct"
MATERIALS = {"Shroud": "dark"}          # a solid not named here is body paint (finishes.json)
LUMP = "body_3"
KEEP: dict = {}

# name: (first guess, low, high, snap step)
PARAMS = {
    "centre_y": (0.68, 0.50, 0.85, 0.01),
    "front_z":  (3.30, 3.10, 3.50, 0.01),
    "length":   (0.62, 0.40, 0.80, 0.01),
    "outer_r":  (0.80, 0.65, 0.95, 0.005),
    "wall":     (0.13, 0.04, 0.25, 0.005),
}


def build(p: dict) -> dict[str, bd.Shape]:
    low = (bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)
    ring = bd.Cylinder(p["outer_r"], p["length"], align=low) - bd.Pos(0, 0, -0.01) * bd.Cylinder(
        p["outer_r"] - p["wall"], p["length"] + 0.02, align=low)
    return {"Shroud": bd.Pos(0, p["centre_y"], p["front_z"]) * ring}
