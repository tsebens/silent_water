"""Dive suit torso (written from the colour-split target `torso` and the concept turnaround; #2266).

Three rigid pieces that move as one: the trunk shell from belt to collar, lofted smoothly through four rounded
sections; a shoulder cap each side; and the apron, a plate tapering to a point over the front of the hips.
Crew frame, metres: feet on Y = 0, front +Z, left -X. Rides on the `chest` bone.
"""
import build123d as bd

NAME = "torso"
LUMP = "torso"
BONE = "chest"
GRID_STEP = 2

# name: (first guess, low, high, snap step)
PARAMS = {
    "z":            (0.095, 0.05, 0.14, 0.005),    # the sections' shared centre, fore and aft
    "belt_y":       (1.07, 1.02, 1.12, 0.01),
    "belt_w":       (0.42, 0.34, 0.50, 0.01),
    "belt_d":       (0.33, 0.26, 0.40, 0.01),
    "ribs_y":       (1.28, 1.20, 1.34, 0.01),
    "ribs_w":       (0.46, 0.38, 0.56, 0.01),
    "ribs_d":       (0.36, 0.28, 0.42, 0.01),
    "chest_y":      (1.50, 1.42, 1.56, 0.01),
    "chest_w":      (0.50, 0.40, 0.60, 0.01),
    "chest_d":      (0.36, 0.26, 0.42, 0.01),
    "top_y":        (1.65, 1.58, 1.70, 0.01),
    "top_w":        (0.36, 0.26, 0.46, 0.01),
    "top_d":        (0.16, 0.10, 0.30, 0.01),
    "cap_x":        (0.26, 0.20, 0.32, 0.005),     # shoulder cap: centre, and half sizes across, up, fore and aft
    "cap_y":        (1.45, 1.38, 1.52, 0.005),
    "cap_w":        (0.080, 0.04, 0.12, 0.005),
    "cap_h":        (0.090, 0.05, 0.14, 0.005),
    "cap_d":        (0.110, 0.06, 0.16, 0.005),
    "apron_tip_y":  (0.80, 0.76, 0.92, 0.01),
    "apron_w":      (0.44, 0.30, 0.50, 0.01),      # its width where it leaves the belt
    "apron_d":      (0.16, 0.08, 0.22, 0.01),      # its thickness, back from the trunk's front
}


def section(y: float, w: float, d: float, z: float) -> bd.Sketch:
    return bd.Pos(0, y, z) * bd.Rot(-90, 0, 0) * bd.RectangleRounded(w, d, 0.35 * min(w, d))


def check(p: dict) -> bool:
    return p["belt_y"] + 0.08 < p["ribs_y"] < p["chest_y"] - 0.08 and p["chest_y"] + 0.05 < p["top_y"] and p["apron_tip_y"] < p["belt_y"] - 0.08


def build(p: dict) -> dict[str, bd.Shape]:
    shell = bd.loft([section(p["belt_y"], p["belt_w"], p["belt_d"], p["z"]), section(p["ribs_y"], p["ribs_w"], p["ribs_d"], p["z"]),
                     section(p["chest_y"], p["chest_w"], p["chest_d"], p["z"]), section(p["top_y"], p["top_w"], p["top_d"], p["z"])])
    cap = bd.scale(bd.Sphere(1.0), by=(p["cap_w"], p["cap_h"], p["cap_d"]))
    front = p["z"] + p["belt_d"] / 2
    tri = bd.Polygon((-p["apron_w"] / 2, p["belt_y"] + 0.04), (p["apron_w"] / 2, p["belt_y"] + 0.04), (0.0, p["apron_tip_y"]), align=None)
    apron = bd.Pos(0, 0, front - p["apron_d"]) * bd.extrude(tri, p["apron_d"])
    return {"Shell": shell, "CapStarboard": bd.Pos(p["cap_x"], p["cap_y"], p["z"]) * cap, "CapPort": bd.Pos(-p["cap_x"], p["cap_y"], p["z"]) * cap, "Apron": apron}
