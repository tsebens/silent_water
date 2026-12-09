"""Dive suit helmet (written from the colour-split target `helmet` and the concept turnaround; #2266).

A rounded shell; a frame standing forward of it round the visor, whose top edge is the brim; a jaw piece under the
frame; and a neck guard tapering down onto the chest. Crew frame, metres: feet on Y = 0, front +Z,
left -X. Rides on the `head` bone. The visor is its own part (visor.py) and is cut out of the shell.
"""
import build123d as bd

NAME = "helmet"
LUMP = "helmet"
BONE = "head"
MATERIALS = {"Shell": "paint", "Frame": "paint", "Jaw": "dark", "Guard": "dark"}

STAND = (bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)

# name: (first guess, low, high, snap step)
PARAMS = {
    "y":          (1.755, 1.70, 1.82, 0.005),     # the shell's centre
    "z":          (0.1, 0.05, 0.15, 0.005),
    "half_w":     (0.15, 0.13, 0.20, 0.005),    # the shell's half sizes: across, up, fore and aft
    "half_h":     (0.205, 0.14, 0.23, 0.005),
    "half_d":     (0.155, 0.13, 0.21, 0.005),
    "guard_y":    (1.365, 1.36, 1.50, 0.005),     # the neck guard's lower tip
    "guard_r":    (0.165, 0.10, 0.19, 0.005),    # its radius where it meets the shell
    "guard_tip":  (0.1, 0.01, 0.10, 0.005),    # and at its tip
    "guard_z":    (0.08, 0.04, 0.14, 0.005),
    "frame_y":    (1.8, 1.70, 1.80, 0.005),     # the visor frame: centre, half sizes across and up, depth back from its front
    "frame_z":    (0.21, 0.20, 0.28, 0.005),
    "frame_rx":   (0.13, 0.12, 0.17, 0.005),
    "frame_ry":   (0.125, 0.11, 0.17, 0.005),
    "frame_d":    (0.12, 0.05, 0.16, 0.005),
    "jaw_y":      (1.595, 1.48, 1.60, 0.005),     # the jaw piece: centre height, width, how far forward it reaches
    "jaw_w":      (0.1, 0.08, 0.20, 0.005),
    "jaw_z":      (0.27, 0.22, 0.29, 0.005),
}

FRAME_WALL = 0.035                                 # the visor frame's width, rim to opening
JAW_H = 0.07
JAW_D = 0.10


def build(p: dict) -> dict[str, bd.Shape]:
    shell = bd.Pos(0, p["y"], p["z"]) * bd.scale(bd.Sphere(1.0), by=(p["half_w"], p["half_h"], p["half_d"]))
    top = p["y"] - 0.5 * p["half_h"]                # the guard runs up into the shell's lower half
    guard = bd.Pos(0, p["guard_y"], p["guard_z"]) * bd.Rot(-90, 0, 0) * bd.Cone(p["guard_tip"], p["guard_r"], max(top - p["guard_y"], 0.02), align=STAND)
    band = bd.Ellipse(p["frame_rx"], p["frame_ry"]) - bd.Ellipse(p["frame_rx"] - FRAME_WALL, p["frame_ry"] - FRAME_WALL)
    frame = bd.Pos(0, p["frame_y"], p["frame_z"] - p["frame_d"]) * bd.extrude(band, p["frame_d"])
    jaw = bd.Pos(0, p["jaw_y"], p["jaw_z"] - JAW_D / 2) * bd.Box(p["jaw_w"], JAW_H, JAW_D)
    return {"Shell": shell, "Guard": guard, "Frame": frame, "Jaw": bd.fillet(jaw.edges(), 0.015)}
