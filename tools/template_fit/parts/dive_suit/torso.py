"""Dive suit torso (written from the colour-split target `torso` and the concept turnaround; #2266).

Rigid pieces that move as one: the trunk shell from belt to collar, lofted smoothly through four rounded sections; a
belt band round its foot; a shoulder pad each side, a flattened plate sloping down and outward over the arm; and the
apron, a rounded guard hanging from the belt over the hips.
Crew frame, metres: feet on Y = 0, front +Z, left -X. Rides on the `chest` bone.
"""
import build123d as bd

NAME = "torso"
LUMP = "torso"
BONE = "chest"
MATERIALS = {"Belt": "dark", "PadStarboard": "trim", "PadPort": "trim"}
GRID_STEP = 2

# name: (first guess, low, high, snap step)
PARAMS = {
    "z":            (0.07, 0.05, 0.14, 0.005),    # the sections' shared centre, fore and aft
    "belt_y":       (1.09, 1.02, 1.12, 0.01),
    "belt_w":       (0.37, 0.34, 0.50, 0.01),
    "belt_d":       (0.31, 0.26, 0.40, 0.01),
    "ribs_y":       (1.21, 1.20, 1.34, 0.01),
    "ribs_w":       (0.38, 0.38, 0.56, 0.01),
    "ribs_d":       (0.38, 0.28, 0.42, 0.01),
    "chest_y":      (1.48, 1.42, 1.56, 0.01),
    "chest_w":      (0.4, 0.40, 0.60, 0.01),
    "chest_d":      (0.37, 0.26, 0.42, 0.01),
    "top_y":        (1.65, 1.58, 1.70, 0.01),
    "top_w":        (0.36, 0.26, 0.46, 0.01),
    "top_d":        (0.18, 0.10, 0.30, 0.01),
    "pad_x":        (0.225, 0.20, 0.30, 0.005),     # shoulder pad: centre, half sizes (along its slope, thickness, fore-aft), slope
    "pad_y":        (1.525, 1.44, 1.58, 0.005),
    "pad_len":      (0.125, 0.08, 0.16, 0.005),
    "pad_thick":    (0.04, 0.03, 0.08, 0.005),
    "pad_d":        (0.11, 0.09, 0.17, 0.005),
    "pad_slope":    (48.0, 10.0, 60.0, 1.0),       # degrees down from level, outward
    "apron_tip_y":  (0.78, 0.76, 0.92, 0.01),      # the apron's lowest point
    "apron_w":      (0.39, 0.24, 0.44, 0.01),      # its width at the belt
    "apron_z":      (0.11, 0.04, 0.16, 0.005),     # its centre and half depth, fore and aft
    "apron_d":      (0.155, 0.08, 0.20, 0.005),
}

BELT_H = 0.07                                      # the belt band's height
BELT_PROUD = 0.03                                  # and how much wider and deeper than the shell it is


def section(y: float, w: float, d: float, z: float) -> bd.Sketch:
    return bd.Pos(0, y, z) * bd.Rot(-90, 0, 0) * bd.RectangleRounded(w, d, 0.35 * min(w, d))


def check(p: dict) -> bool:
    return p["belt_y"] + 0.08 < p["ribs_y"] < p["chest_y"] - 0.08 and p["chest_y"] + 0.05 < p["top_y"] and p["apron_tip_y"] < p["belt_y"] - 0.08


def build(p: dict) -> dict[str, bd.Shape]:
    shell = bd.loft([section(p["belt_y"], p["belt_w"], p["belt_d"], p["z"]), section(p["ribs_y"], p["ribs_w"], p["ribs_d"], p["z"]),
                     section(p["chest_y"], p["chest_w"], p["chest_d"], p["z"]), section(p["top_y"], p["top_w"], p["top_d"], p["z"])])
    belt = bd.extrude(section(p["belt_y"], p["belt_w"] + BELT_PROUD, p["belt_d"] + BELT_PROUD, p["z"]), BELT_H)
    pad = bd.scale(bd.Sphere(1.0), by=(p["pad_len"], p["pad_thick"], p["pad_d"]))
    starboard = bd.Pos(p["pad_x"], p["pad_y"], p["z"]) * bd.Rot(0, 0, -p["pad_slope"]) * pad
    port = bd.Pos(-p["pad_x"], p["pad_y"], p["z"]) * bd.Rot(0, 0, p["pad_slope"]) * pad
    apron = bd.Pos(0, p["belt_y"], p["apron_z"]) * bd.scale(bd.Sphere(1.0), by=(p["apron_w"] / 2, p["belt_y"] - p["apron_tip_y"], p["apron_d"]))
    return {"Shell": shell, "Belt": belt, "PadStarboard": starboard, "PadPort": port, "Apron": apron}
