"""Observation dome (written from the colour region `regions.py` found on the template skin, and render-style image 4; #2262).

The volume scorer cannot see the dome: the template is a filled solid, so the glass and the hull behind it are one
lump. The dome's numbers come from the dark glass region of the texture instead: a sphere fitted to the region, and
an oval fitted to its rim as seen from ahead. The glass is the part of that sphere showing through the oval window;
the rim is a band around the window's edge. Sub frame, metres.

Where the window is wider than the sphere (as fitted, by 3 cm a side) the glass simply runs out to the sphere's
widest point.
"""
import build123d as bd

NAME = "dome"
REGION = "dome"                     # the region in regions.py's output this part is checked against
MIRROR = False

# name: (first guess, low, high, snap step). First guesses are regions.py's fit, snapped to the step.
PARAMS = {
    "centre_y":      (0.12, 0.00, 0.25, 0.01),
    "centre_z":      (-2.74, -2.90, -2.60, 0.01),
    "radius":        (1.29, 1.15, 1.40, 0.01),
    "window_y":      (0.18, 0.00, 0.35, 0.01),
    "window_half_w": (1.32, 1.00, 1.45, 0.01),
    "window_half_h": (1.15, 0.90, 1.30, 0.01),
    "rim_width":     (0.06, 0.02, 0.12, 0.01),
    "rim_proud":     (0.02, 0.00, 0.06, 0.01),
}


def _window(p: dict, grow: float = 0.0) -> bd.Shape:
    """The window as a prism running forward from the sphere's centre plane to past the bow."""
    reach = p["radius"] + 0.5
    oval = bd.Ellipse(p["window_half_w"] + grow, p["window_half_h"] + grow)
    return bd.Pos(0, p["window_y"], p["centre_z"] - reach) * bd.extrude(oval, reach)


def build(p: dict) -> dict[str, bd.Shape]:
    at = bd.Pos(0, p["centre_y"], p["centre_z"])
    glass = (at * bd.Sphere(p["radius"])) & _window(p)
    band = (at * bd.Sphere(p["radius"] + p["rim_proud"])) - (at * bd.Sphere(p["radius"] - 0.05))
    rim = band & (_window(p, p["rim_width"]) - _window(p))
    return {"Glass": glass, "Rim": rim}
