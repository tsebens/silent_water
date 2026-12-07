"""Dive suit helmet (written from the colour-split target `helmet` and the concept turnaround; #2266).

A rounded shell with a neck guard tapering down from it onto the chest. Crew frame, metres: feet on Y = 0, front +Z,
left -X. Rides on the `head` bone. The visor is its own part (visor.py) and is cut out of the shell.
"""
import build123d as bd

NAME = "helmet"
LUMP = "helmet"
BONE = "head"
MATERIALS = {"Shell": "paint", "Guard": "dark"}

STAND = (bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)

# name: (first guess, low, high, snap step)
PARAMS = {
    "y":          (1.76, 1.70, 1.82, 0.005),     # the shell's centre
    "z":          (0.10, 0.05, 0.15, 0.005),
    "half_w":     (0.165, 0.13, 0.20, 0.005),    # the shell's half sizes: across, up, fore and aft
    "half_h":     (0.190, 0.14, 0.23, 0.005),
    "half_d":     (0.170, 0.13, 0.21, 0.005),
    "guard_y":    (1.40, 1.36, 1.50, 0.005),     # the neck guard's lower tip
    "guard_r":    (0.150, 0.10, 0.19, 0.005),    # its radius where it meets the shell
    "guard_tip":  (0.030, 0.01, 0.10, 0.005),    # and at its tip
    "guard_z":    (0.09, 0.04, 0.14, 0.005),
}


def build(p: dict) -> dict[str, bd.Shape]:
    shell = bd.Pos(0, p["y"], p["z"]) * bd.scale(bd.Sphere(1.0), by=(p["half_w"], p["half_h"], p["half_d"]))
    top = p["y"] - 0.5 * p["half_h"]                # the guard runs up into the shell's lower half
    guard = bd.Pos(0, p["guard_y"], p["guard_z"]) * bd.Rot(-90, 0, 0) * bd.Cone(p["guard_tip"], p["guard_r"], max(top - p["guard_y"], 0.02), align=STAND)
    return {"Shell": shell, "Guard": guard}
