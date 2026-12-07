"""Propeller hub and struts (written from the template lump `body_5` and render-style image 4; #2262).

A round hub on the shaft line between the tail and the duct, with two flat struts crossing it as an X. The template
has no separate blades here, only this filled cross. Sub frame, metres.
"""
import build123d as bd

from _shapes import LOW

NAME = "prop_hub"
MATERIALS = {"Hub": "dark", "StrutA": "dark", "StrutB": "dark"}          # a solid not named here is body paint (finishes.json)
LUMP = "body_5"
KEEP: dict = {}

# name: (first guess, low, high, snap step)
PARAMS = {
    "centre_y":     (0.72, 0.55, 0.90, 0.01),
    "front_z":      (2.76, 2.60, 2.95, 0.01),
    "length":       (0.42, 0.20, 0.60, 0.01),
    "hub_r":        (0.24, 0.10, 0.36, 0.005),
    "strut_reach":  (0.36, 0.20, 0.50, 0.01),
    "strut_thick":  (0.12, 0.04, 0.30, 0.01),
}


def build(p: dict) -> dict[str, bd.Shape]:
    at = bd.Pos(0, p["centre_y"], p["front_z"])
    bar = bd.Box(2 * p["strut_reach"], p["strut_thick"], p["length"], align=LOW)
    return {"Hub": at * bd.Cylinder(p["hub_r"], p["length"], align=LOW),
            "StrutA": at * bd.Rot(0, 0, 45) * bar, "StrutB": at * bd.Rot(0, 0, -45) * bar}
