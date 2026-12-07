"""Dive suit leg (written from the colour-split target `leg` and the concept turnaround; #2266).

The starboard leg; the port one is its mirror image. A thigh and a shin, each lofted through oval sections; the
thigh has a fuller section part-way down. Crew frame, metres: feet on Y = 0, front +Z, left -X. The thigh rides on
`thigh`, the shin on `shin`.
"""
import build123d as bd

NAME = "leg"
LUMP = "leg"
MIRROR = True
GRID_STEP = 2
BONE = {"Thigh": "thigh", "Shin": "shin"}

# name: (first guess, low, high, snap step). Each section: centre across and fore-aft, then half sizes the same way.
PARAMS = {
    "hip_y":    (1.06, 1.00, 1.10, 0.01),
    "hip_x":    (0.115, 0.09, 0.14, 0.005),
    "hip_z":    (0.05, 0.00, 0.09, 0.005),
    "hip_rx":   (0.105, 0.07, 0.13, 0.005),
    "hip_rz":   (0.125, 0.08, 0.16, 0.005),
    "mid_y":    (0.88, 0.78, 0.96, 0.01),
    "mid_x":    (0.125, 0.10, 0.15, 0.005),
    "mid_z":    (0.07, 0.03, 0.11, 0.005),
    "mid_rx":   (0.125, 0.09, 0.15, 0.005),
    "mid_rz":   (0.150, 0.10, 0.18, 0.005),
    "knee_y":   (0.58, 0.52, 0.66, 0.01),
    "knee_x":   (0.122, 0.10, 0.15, 0.005),
    "knee_z":   (0.09, 0.05, 0.13, 0.005),
    "knee_rx":  (0.105, 0.07, 0.13, 0.005),
    "knee_rz":  (0.110, 0.07, 0.14, 0.005),
    "ankle_y":  (0.25, 0.22, 0.30, 0.01),
    "ankle_x":  (0.110, 0.09, 0.13, 0.005),
    "ankle_z":  (0.020, -0.02, 0.06, 0.005),
    "ankle_rx": (0.095, 0.06, 0.12, 0.005),
    "ankle_rz": (0.095, 0.06, 0.12, 0.005),
}


def oval(p: dict, at: str) -> bd.Sketch:
    return bd.Pos(p[f"{at}_x"], p[f"{at}_y"], p[f"{at}_z"]) * bd.Rot(-90, 0, 0) * bd.Ellipse(p[f"{at}_rx"], p[f"{at}_rz"])


def build(p: dict) -> dict[str, bd.Shape]:
    return {"Thigh": bd.loft([oval(p, "hip"), oval(p, "mid"), oval(p, "knee")]), "Shin": bd.loft([oval(p, "knee"), oval(p, "ankle")])}
