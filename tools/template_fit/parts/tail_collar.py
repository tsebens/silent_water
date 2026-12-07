"""Tail collar (written from the template lump `body_1` and render-style image 4; #2262).

A thick band round the tail where the hull meets the duct's struts. The template's band is wider than tall and has
its top hidden under the roof slab, so this is an oval ring, complete all the way round. Sub frame, metres.
"""
import build123d as bd

NAME = "tail_collar"
MATERIALS = {"Collar": "dark"}          # a solid not named here is body paint (finishes.json)
LUMP = "body_1"
KEEP: dict = {}

# name: (first guess, low, high, snap step)
PARAMS = {
    "centre_y":    (0.62, 0.30, 0.90, 0.01),
    "half_width":  (1.20, 0.90, 1.30, 0.01),
    "half_height": (1.06, 0.80, 1.30, 0.01),
    "wall":        (0.35, 0.08, 0.80, 0.01),
    "front_z":     (2.00, 1.80, 2.30, 0.01),
    "length":      (0.70, 0.30, 0.90, 0.01),
}


def build(p: dict) -> dict[str, bd.Shape]:
    wall = min(p["wall"], p["half_width"] - 0.05, p["half_height"] - 0.05)
    ring = bd.Ellipse(p["half_width"], p["half_height"]) - bd.Ellipse(p["half_width"] - wall, p["half_height"] - wall)
    return {"Collar": bd.Pos(0, p["centre_y"], p["front_z"]) * bd.extrude(ring, p["length"])}
