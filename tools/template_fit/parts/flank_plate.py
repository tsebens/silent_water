"""flank plate, starboard (written from the template lump `body_10` and render-style image 4; #2262).

A raised square plate high on the flank behind the dome. It is turned a few degrees to follow the hull's curve toward the bow.
Sub frame, metres. The port one is this one mirrored.
"""
import build123d as bd

from _shapes import flank_block

NAME = "flank_plate"
LUMP = "body_10"
MIRROR = True
KEEP: dict = {}

# name: (first guess, low, high, snap step)
PARAMS = {
    "outboard_x": (1.50, 1.25, 1.65, 0.01),
    "mid_y":      (1.05, 0.8500000000000001, 1.25, 0.01),
    "mid_z":      (-2.44, -2.69, -2.19, 0.01),
    "length":     (0.48, 0.20, 1.30, 0.01),
    "height":     (0.52, 0.15, 0.80, 0.01),
    "yaw_deg":    (15.0, -45.0, 45.0, 1.0),
}


def build(p: dict) -> dict[str, bd.Shape]:
    return {"Block": flank_block(p["outboard_x"], p["mid_y"], p["mid_z"], p["length"], p["height"], p["yaw_deg"])}
