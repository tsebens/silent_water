"""flank sill, starboard (written from the template lump `body_7` and render-style image 4; #2262).

A long low block on the flank below the square side plate. It is turned a few degrees to follow the hull's curve toward the bow.
Sub frame, metres. The port one is this one mirrored.
"""
import build123d as bd

from _shapes import flank_block

NAME = "flank_sill"
LUMP = "body_7"
MIRROR = True
KEEP: dict = {}

# name: (first guess, low, high, snap step)
PARAMS = {
    "outboard_x": (1.72, 1.47, 1.8699999999999999, 0.01),
    "mid_y":      (0.43, 0.22999999999999998, 0.63, 0.01),
    "mid_z":      (-2.19, -2.44, -1.94, 0.01),
    "length":     (1.00, 0.20, 1.30, 0.01),
    "height":     (0.44, 0.15, 0.80, 0.01),
    "yaw_deg":    (15.0, -45.0, 45.0, 1.0),
}


def build(p: dict) -> dict[str, bd.Shape]:
    return {"Block": flank_block(p["outboard_x"], p["mid_y"], p["mid_z"], p["length"], p["height"], p["yaw_deg"])}
