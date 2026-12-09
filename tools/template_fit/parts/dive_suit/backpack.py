"""Dive suit backpack (written from the colour-split target `backpack` and the concept turnaround; #2266).

A tank housing with rounded corners on the back, and a narrower base under it where the nozzles sit.
Crew frame, metres: feet on Y = 0, front +Z, left -X. Rides on the `backpack` bone.
"""
import build123d as bd

NAME = "backpack"
LUMP = "backpack"
BONE = "backpack"
MATERIALS = {"Base": "dark"}

# name: (first guess, low, high, snap step)
PARAMS = {
    "z_front":   (-0.055, -0.10, -0.04, 0.005),   # the face against the back
    "tank_w":    (0.27, 0.24, 0.34, 0.01),
    "tank_d":    (0.22, 0.16, 0.26, 0.01),
    "tank_y0":   (1.23, 1.18, 1.30, 0.01),
    "tank_y1":   (1.62, 1.56, 1.68, 0.01),
    "base_w":    (0.17, 0.10, 0.24, 0.01),
    "base_d":    (0.09, 0.06, 0.16, 0.01),
    "base_y0":   (1.13, 1.08, 1.16, 0.01),
    "base_z":    (-0.165, -0.20, -0.12, 0.005),   # the base's centre, fore and aft
}


def block(w: float, d: float, zc: float, y0: float, y1: float) -> bd.Shape:
    return bd.extrude(bd.Pos(0, y0, zc) * bd.Rot(-90, 0, 0) * bd.RectangleRounded(w, d, 0.3 * min(w, d)), y1 - y0)


def build(p: dict) -> dict[str, bd.Shape]:
    tank = block(p["tank_w"], p["tank_d"], p["z_front"] - p["tank_d"] / 2, p["tank_y0"], p["tank_y1"])
    base = block(p["base_w"], p["base_d"], p["base_z"], p["base_y0"], p["tank_y0"] + 0.02)
    return {"Tank": tank, "Base": base}
