"""Dive suit arm (written from the colour-split target `arm` and the concept turnaround; #2266).

The starboard arm; the port one is its mirror image. A shoulder mass, then an upper arm and a forearm, each a tapered
tube between joints. Crew frame, metres: feet on Y = 0, front +Z, left -X. The shoulder and upper arm ride on
`upper_arm`, the forearm on `forearm`.
"""
import build123d as bd

NAME = "arm"
LUMP = "arm"
MIRROR = True
BONE = {"Shoulder": "upper_arm", "UpperArm": "upper_arm", "Forearm": "forearm"}

# name: (first guess, low, high, snap step)
PARAMS = {
    "sh_x":    (0.19, 0.14, 0.26, 0.005),     # shoulder joint
    "sh_y":    (1.42, 1.36, 1.48, 0.005),
    "sh_z":    (0.045, 0.00, 0.09, 0.005),
    "sh_w":    (0.13, 0.07, 0.17, 0.005),     # shoulder mass, half sizes: across, up, fore and aft
    "sh_h":    (0.09, 0.05, 0.13, 0.005),
    "sh_d":    (0.11, 0.06, 0.14, 0.005),
    "el_x":    (0.285, 0.25, 0.32, 0.005),    # elbow joint
    "el_y":    (1.25, 1.18, 1.30, 0.005),
    "el_z":    (0.012, -0.03, 0.05, 0.005),
    "wr_x":    (0.31, 0.27, 0.34, 0.005),     # wrist joint
    "wr_y":    (0.97, 0.94, 1.02, 0.005),
    "wr_z":    (0.07, 0.03, 0.11, 0.005),
    "r_sh":    (0.080, 0.05, 0.11, 0.005),    # tube radius at each joint
    "r_el":    (0.072, 0.05, 0.09, 0.005),
    "r_wr":    (0.060, 0.04, 0.08, 0.005),
}


def tube(a: tuple, ra: float, b: tuple, rb: float) -> bd.Shape:
    """A tapered tube from point a to point b."""
    way = bd.Vector(*b) - bd.Vector(*a)
    return bd.loft([bd.Plane(origin=a, z_dir=way) * bd.Circle(ra), bd.Plane(origin=b, z_dir=way) * bd.Circle(rb)])


def build(p: dict) -> dict[str, bd.Shape]:
    sh, el, wr = (p["sh_x"], p["sh_y"], p["sh_z"]), (p["el_x"], p["el_y"], p["el_z"]), (p["wr_x"], p["wr_y"], p["wr_z"])
    shoulder = bd.Pos(*sh) * bd.scale(bd.Sphere(1.0), by=(p["sh_w"], p["sh_h"], p["sh_d"]))
    return {"Shoulder": shoulder, "UpperArm": tube(sh, p["r_sh"], el, p["r_el"]), "Forearm": tube(el, p["r_el"], wr, p["r_wr"])}
