"""Dive suit hoses (written from the colour-split target `hoses` and the concept turnaround; #2266).

Two hoses each side, the port pair the mirror image of the starboard pair. The collar hose leaves the top of the
backpack, runs over the shoulder and round the base of the helmet, and meets its twin at the centre of the chest.
The waist hose leaves the foot of the backpack, runs round the side of the waist and up onto the chest.
Both paths were traced from the target and are fixed here; only the hose radii are tuned.
Crew frame, metres: feet on Y = 0, front +Z, left -X. Rides on the `chest` bone.
"""
import build123d as bd

NAME = "hoses"
LUMP = "hoses"
BONE = "chest"
MATERIALS = {"CollarStarboard": "dark", "CollarPort": "dark", "WaistStarboard": "dark", "WaistPort": "dark"}

COLLAR_PATH = [(0.085, 1.640, -0.215), (0.090, 1.660, -0.180), (0.122, 1.692, -0.135), (0.163, 1.714, -0.075), (0.180, 1.695, -0.015),
               (0.180, 1.660, 0.060), (0.161, 1.639, 0.135), (0.113, 1.600, 0.195), (0.040, 1.595, 0.235), (0.0, 1.595, 0.240)]
WAIST_PATH = [(0.110, 1.270, -0.190), (0.146, 1.252, -0.165), (0.180, 1.203, -0.105), (0.212, 1.146, -0.045), (0.218, 1.122, 0.010),
              (0.228, 1.110, 0.105), (0.210, 1.121, 0.165), (0.171, 1.178, 0.225), (0.150, 1.200, 0.245), (0.120, 1.225, 0.235)]

# name: (first guess, low, high, snap step)
PARAMS = {
    "collar_r": (0.0225, 0.015, 0.040, 0.0025),
    "waist_r":  (0.025, 0.015, 0.040, 0.0025),
}


def hose(points: list, r: float) -> bd.Shape:
    path = bd.Spline(*points)
    return bd.sweep(bd.Plane(origin=path @ 0, z_dir=path % 0) * bd.Circle(r), path)


def build(p: dict) -> dict[str, bd.Shape]:
    collar, waist = hose(COLLAR_PATH, p["collar_r"]), hose(WAIST_PATH, p["waist_r"])
    return {"CollarStarboard": collar, "CollarPort": bd.mirror(collar, bd.Plane.YZ), "WaistStarboard": waist, "WaistPort": bd.mirror(waist, bd.Plane.YZ)}
