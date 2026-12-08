"""Roof hatch (written from the template lump `body_4` and render-style image 4; #2262).

A low rounded plinth on the roof's centreline carrying a round hatch forward and a box housing aft.
Sub frame, metres: bow -Z, +X starboard, Y up. The plinth's underside is buried in the roof.
"""
import build123d as bd

from _shapes import UP, post, slab

NAME = "roof_hatch"
MATERIALS = {"Plinth": "trim"}          # a solid not named here is body paint (finishes.json)
LUMP = "body_4"
KEEP: dict = {}
BURIED_Y = 1.70

# name: (first guess, low, high, snap step)
PARAMS = {
    "plinth_half_width": (0.55, 0.35, 0.62, 0.01),
    "plinth_front_z":    (-1.00, -1.10, -0.70, 0.01),
    "plinth_length":     (1.84, 1.20, 1.95, 0.01),
    "plinth_top":        (1.95, 1.82, 2.10, 0.01),
    "plinth_corner":     (0.12, 0.02, 0.25, 0.01),
    "hatch_z":           (-0.35, -0.80, 0.20, 0.01),
    "hatch_r":           (0.38, 0.20, 0.55, 0.005),
    "hatch_top":         (2.10, 1.95, 2.26, 0.01),
    "box_front_z":       (0.25, -0.10, 0.60, 0.01),
    "box_length":        (0.50, 0.15, 0.80, 0.01),
    "box_half_width":    (0.25, 0.10, 0.45, 0.01),
    "box_top":           (2.22, 2.00, 2.26, 0.01),
}


def build(p: dict) -> dict[str, bd.Shape]:
    w, n = 2 * p["plinth_half_width"], p["plinth_length"]
    outline = bd.RectangleRounded(w, n, min(p["plinth_corner"], w / 2 - 0.01, n / 2 - 0.01))
    plinth = bd.Pos(0, BURIED_Y, p["plinth_front_z"] + n / 2) * UP * bd.extrude(outline, p["plinth_top"] - BURIED_Y)
    hatch = post(0, BURIED_Y, p["hatch_z"], p["hatch_r"], p["hatch_top"])
    box = slab(-p["box_half_width"], p["box_half_width"], BURIED_Y, p["box_top"], p["box_front_z"], p["box_front_z"] + p["box_length"])
    return {"Plinth": plinth, "Hatch": hatch, "Housing": box}
