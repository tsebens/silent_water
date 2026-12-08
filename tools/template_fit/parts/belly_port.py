"""Belly port, starboard (written from the template lump `body_9` and render-style image 4; #2262).

A round disc standing a little proud of the hull low on the belly, facing down and outboard. Sub frame, metres.
The port one is this one mirrored.
"""
import build123d as bd

from _shapes import LOW, UP

NAME = "belly_port"
LUMP = "body_9"
MIRROR = True
KEEP: dict = {}
DEPTH = 0.40                     # how far the disc runs back into the hull

# name: (first guess, low, high, snap step)
PARAMS = {
    "face_x":   (1.05, 0.80, 1.35, 0.01),      # centre of the outer face
    "face_y":   (-1.82, -2.00, -1.50, 0.01),
    "face_z":   (-0.67, -0.90, -0.45, 0.01),
    "radius":   (0.28, 0.12, 0.40, 0.005),
    "tilt_deg": (40.0, 0.0, 90.0, 1.0),        # 0 faces straight down, 90 straight outboard
}


def build(p: dict) -> dict[str, bd.Shape]:
    disc = bd.Rot(0, 0, p["tilt_deg"]) * UP * bd.Cylinder(p["radius"], DEPTH, align=LOW)
    return {"Disc": bd.Pos(p["face_x"], p["face_y"], p["face_z"]) * disc}
