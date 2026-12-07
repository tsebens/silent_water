"""Dive suit helmet (written from the template segment `head` and the concept turnaround; #2266).

A rounded shell on a collar ring. Crew frame, metres: feet on Y = 0, front +Z, left -X. Rides on the `head` bone.
The visor, lights and hose sockets are not here yet: they are finishes and fittings on this shell, to be found by
colour, not volume.
"""
import build123d as bd

NAME = "helmet"
LUMP = "head"
BONE = "head"

# name: (first guess, low, high, snap step)
PARAMS = {
    "y":         (1.78, 1.70, 1.86, 0.005),     # the shell's centre
    "z":         (0.10, 0.04, 0.16, 0.005),
    "half_w":    (0.180, 0.14, 0.22, 0.005),    # the shell's half sizes: across, up, fore and aft
    "half_h":    (0.170, 0.12, 0.22, 0.005),
    "half_d":    (0.180, 0.14, 0.22, 0.005),
    "collar_r":  (0.170, 0.12, 0.22, 0.005),
    "collar_y":  (1.59, 1.56, 1.66, 0.005),     # the collar's lower edge; it runs up into the shell
    "collar_z":  (0.08, 0.02, 0.14, 0.005),
}


def build(p: dict) -> dict[str, bd.Shape]:
    shell = bd.Pos(0, p["y"], p["z"]) * bd.scale(bd.Sphere(1.0), by=(p["half_w"], p["half_h"], p["half_d"]))
    height = max(p["y"] - p["collar_y"], 0.02)
    collar = bd.Pos(0, p["collar_y"], p["collar_z"]) * bd.Rot(-90, 0, 0) * bd.Cylinder(p["collar_r"], height, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN))
    return {"Shell": shell, "Collar": collar}
