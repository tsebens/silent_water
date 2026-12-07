"""Dive suit torso (written from the template segment `chest` and the concept turnaround; #2266).

The trunk from waist to collar as one lofted shell through four rounded sections: waist, ribs, shoulders, collar base.
Crew frame, metres: feet on Y = 0, front +Z, left -X. Rides on the `chest` bone. The chest plate, harness straps and
hose ports are separate parts on this shell, not here yet.
"""
import build123d as bd

NAME = "torso"
LUMP = "chest"
BONE = "chest"
GRID_STEP = 2

# name: (first guess, low, high, snap step)
PARAMS = {
    "z":            (0.085, 0.04, 0.13, 0.005),    # the sections' shared centre, fore and aft
    "waist_w":      (0.46, 0.36, 0.56, 0.01),
    "waist_d":      (0.32, 0.24, 0.40, 0.01),
    "ribs_y":       (1.15, 1.05, 1.25, 0.01),
    "ribs_w":       (0.50, 0.40, 0.62, 0.01),
    "ribs_d":       (0.34, 0.26, 0.42, 0.01),
    "shoulder_y":   (1.42, 1.32, 1.50, 0.01),
    "shoulder_w":   (0.58, 0.46, 0.66, 0.01),
    "shoulder_d":   (0.36, 0.26, 0.44, 0.01),
    "top_w":        (0.40, 0.30, 0.56, 0.01),
    "top_d":        (0.30, 0.22, 0.40, 0.01),
}
WAIST_Y, TOP_Y = 0.85, 1.59          # the segment's lower and upper cuts (segments/joints.json: waist_y, neck_y)


def section(y: float, w: float, d: float, z: float) -> bd.Sketch:
    return bd.Pos(0, y, z) * bd.Rot(-90, 0, 0) * bd.RectangleRounded(w, d, 0.3 * min(w, d))


def check(p: dict) -> bool:
    return p["ribs_y"] + 0.08 < p["shoulder_y"]


def build(p: dict) -> dict[str, bd.Shape]:
    faces = [section(WAIST_Y, p["waist_w"], p["waist_d"], p["z"]), section(p["ribs_y"], p["ribs_w"], p["ribs_d"], p["z"]),
             section(p["shoulder_y"], p["shoulder_w"], p["shoulder_d"], p["z"]), section(TOP_Y, p["top_w"], p["top_d"], p["z"])]
    return {"Shell": bd.loft(faces, ruled=True)}
