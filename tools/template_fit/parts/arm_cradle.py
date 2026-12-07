"""Manipulator arm cradle under the chin (written from the template lump `body_0` and render-style image 4; #2262).

The template's lump is a tangle: a base bar across the chin, a central turret rising into the hull, a block on each
side, and a round lens housing pointing forward. This is that reading, as five solids. It is a stand-in for a real
folding arm, which would need the art, not this mesh. Sub frame, metres: bow -Z, +X starboard, Y up.
"""
import build123d as bd

from _shapes import LOW, post, slab

NAME = "arm_cradle"
MATERIALS = {"Base": "dark", "Turret": "dark", "SideStarboard": "dark", "SidePort": "dark", "Lens": "dark"}          # a solid not named here is body paint (finishes.json)
LUMP = "body_0"
KEEP: dict = {}

# name: (first guess, low, high, snap step)
PARAMS = {
    "base_half_width": (1.00, 0.60, 1.05, 0.01),
    "base_bottom":     (-2.30, -2.34, -2.10, 0.01),
    "base_top":        (-1.95, -2.15, -1.60, 0.01),
    "base_front_z":    (-3.00, -3.40, -2.60, 0.01),
    "base_length":     (0.90, 0.30, 1.30, 0.01),
    "turret_z":        (-2.70, -3.20, -2.20, 0.01),
    "turret_r":        (0.30, 0.12, 0.50, 0.005),
    "turret_top":      (-1.10, -1.60, -1.00, 0.01),
    "side_x":          (0.80, 0.50, 0.95, 0.01),
    "side_half_width": (0.20, 0.08, 0.35, 0.01),
    "side_top":        (-1.55, -1.90, -1.20, 0.01),
    "side_front_z":    (-2.90, -3.30, -2.30, 0.01),
    "side_length":     (1.00, 0.30, 1.40, 0.01),
    "lens_r":          (0.25, 0.10, 0.40, 0.005),
    "lens_y":          (-2.00, -2.20, -1.60, 0.01),
    "lens_front_z":    (-3.48, -3.52, -3.10, 0.01),
}


def check(p: dict) -> bool:
    return p["base_top"] > p["base_bottom"] + 0.05 and p["side_top"] > p["base_bottom"] + 0.05


def build(p: dict) -> dict[str, bd.Shape]:
    base = slab(-p["base_half_width"], p["base_half_width"], p["base_bottom"], p["base_top"], p["base_front_z"], p["base_front_z"] + p["base_length"])
    turret = post(0, p["base_bottom"], p["turret_z"], p["turret_r"], p["turret_top"])
    def side(sign: float) -> bd.Shape:
        return slab(sign * p["side_x"] - p["side_half_width"], sign * p["side_x"] + p["side_half_width"], p["base_bottom"], p["side_top"],
                    p["side_front_z"], p["side_front_z"] + p["side_length"])
    lens = bd.Pos(0, p["lens_y"], p["lens_front_z"]) * bd.Cylinder(p["lens_r"], max(p["turret_z"] - p["lens_front_z"], 0.05), align=LOW)
    return {"Base": base, "Turret": turret, "SideStarboard": side(1), "SidePort": side(-1), "Lens": lens}
