"""Exploratory: one side thruster pod as plain numpy, in its own frame and placed in the sub frame.

Local frame: the pod's axis is z (nose at -z, like the sub), origin at the middle of the body. build(T) returns
{part: (verts Nx3, quads Mx4)} in the sub frame (x starboard, y up, z aft) for the starboard pod; mirror x for port.
"""
import math

import numpy as np

from shape import grid_quads

DEFAULTS = {
    # key dimensions (metres)
    "body_len": 1.9, "h_aft": 0.95, "h_front": 1.15,   # the body grows a little toward the intake
    "width_ratio": 0.85,                                 # body width / height (this view cannot see it)
    "exponent": 3.5,                                     # section squareness: 2 = ellipse, higher = boxier
    "noz_len": 0.6, "noz_d": 0.85,                       # the round nozzle aft of the body
    "lip_len": 0.25, "lip_scale": 0.95,                  # the intake lip ahead of the body, as a fraction of the front section
    # placement in the sub frame
    "cx": 2.95, "cy": 0.55, "cz": -1.0,                  # body centre; cx is assumed (flank + stand-off), not fitted
    "yaw_deg": 0.0, "pitch_deg": 0.0,                    # yaw: nose outboard (+); pitch: nose up (+)
}


def section(hh: float, hw: float, n: float, na: int) -> np.ndarray:
    a = 2 * np.pi * np.arange(na) / na
    c, s = np.cos(a), np.sin(a)
    return np.stack([hw * np.sign(c) * np.abs(c) ** (2 / n), hh * np.sign(s) * np.abs(s) ** (2 / n)], axis=-1)


def tube(rows, na):
    """rows: [(z, half_height, half_width, exponent)] from nose to tail -> closed-ended quad shell."""
    v = np.concatenate([np.column_stack([section(hh, hw, n, na), np.full(na, z)]) for z, hh, hw, n in rows])
    return v, grid_quads(len(rows), na)


def local_parts(T: dict, na=32) -> dict:
    L, r = T["body_len"], T["width_ratio"]
    ha, hf, n = T["h_aft"] / 2, T["h_front"] / 2, T["exponent"]
    zf, za = -L / 2, L / 2
    e = 0.08 * L                                         # rounded shoulders at both ends of the body
    body = [(zf, 0.0, 0.0, n), (zf, hf * 0.92, hf * r * 0.92, n), (zf + e, hf, hf * r, n),
            (za - e, ha, ha * r, n), (za, ha * 0.9, ha * r * 0.9, n), (za, 0.0, 0.0, n)]
    rn = T["noz_d"] / 2
    noz = [(za, 0.0, 0.0, 2), (za, rn, rn, 2), (za + T["noz_len"], rn, rn, 2), (za + T["noz_len"], rn * 0.8, rn * 0.8, 2),
           (za + 0.3 * T["noz_len"], rn * 0.8, rn * 0.8, 2), (za + 0.3 * T["noz_len"], 0.0, 0.0, 2)]
    k = T["lip_scale"]
    lh, lw = hf * k, hf * r * k
    lip = [(zf, lh * 0.8, lw * 0.8, 2.6), (zf - T["lip_len"], lh * 0.8, lw * 0.8, 2.6), (zf - T["lip_len"], lh, lw, 2.6), (zf, lh, lw, 2.6)]
    return {"thruster_body": tube(body, na), "thruster_nozzle": tube(noz, na), "thruster_lip": tube(lip, na)}


def place(T: dict, pts: np.ndarray) -> np.ndarray:
    y, p = math.radians(T["yaw_deg"]), math.radians(T["pitch_deg"])
    # nose is -z: yaw + swings the nose toward +x (outboard on starboard); pitch + lifts the nose
    ry = np.array([[math.cos(y), 0, -math.sin(y)], [0, 1, 0], [math.sin(y), 0, math.cos(y)]])
    rx = np.array([[1, 0, 0], [0, math.cos(p), -math.sin(p)], [0, math.sin(p), math.cos(p)]])
    return pts @ (ry @ rx).T + np.array([T["cx"], T["cy"], T["cz"]])


def build(T: dict, na=32) -> dict:
    return {k: (place(T, v), q) for k, (v, q) in local_parts(T, na).items()}


def landmarks(T: dict) -> dict:
    L, hf, r, k = T["body_len"], T["h_front"] / 2, T["width_ratio"], T["lip_scale"]
    zl = -L / 2 - T["lip_len"]
    ring = np.column_stack([section(hf * k, hf * r * k, 2.6, 48), np.full(48, zl)])
    q = 2 * np.pi * np.arange(24) / 24
    rn = T["noz_d"] / 2
    end = np.column_stack([rn * np.cos(q), rn * np.sin(q), np.full(24, L / 2 + T["noz_len"])])
    return {"intake": place(T, ring), "nozzle_end": place(T, end),
            "collar_top": place(T, np.array([[0.0, T["h_aft"] / 2 * 0.9, L / 2]]))}
