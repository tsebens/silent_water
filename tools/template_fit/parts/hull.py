"""Hull and roof slab (written from the template's body lump and render-style image 4; #2262).

The hull is a loft through named stations, bow to tail. Each section is a rounded shape with its widest point at the
waist: above the waist it rises to `top`, below it drops to `bottom`, and the two halves have their own roundness.
The roof slab is the long flat beam on the roof that overhangs the stern; the fitter had folded it into the body.
Sub frame, metres: bow -Z, +X starboard, Y up. The dome is not separate here: the template has it as part of the bow.
"""
import numpy as np
import trimesh
from scipy.interpolate import PchipInterpolator

from _shapes import slab

NAME = "hull"
LUMP = "body"
KEEP: dict = {}
GRID_STEP = 2
STATION_Z = [-4.0, -3.9, -3.6, -3.1, -2.4, -1.6, -0.6, 0.4, 1.4, 2.2, 2.7]
WAIST_Y = [0.10, 0.10, 0.10, 0.10, 0.10, 0.10, 0.10, 0.10, 0.55, 0.90, 1.00]     # height of the widest point
SLAB_AFT_Z = 4.0
_TOP = [0.38, 0.66, 1.07, 1.52, 2.02, 2.06, 1.94, 1.82, 1.80, 1.70, 1.55]
_BOT = [-0.17, -0.43, -0.85, -1.37, -1.89, -1.90, -1.92, -1.58, -0.88, -0.12, 0.20]
_HW = [0.28, 0.52, 0.91, 1.16, 1.43, 1.64, 1.82, 1.58, 1.29, 0.80, 0.60]

# name: (first guess, low, high, snap step)
PARAMS = {}
for _i in range(len(STATION_Z)):
    PARAMS[f"s{_i}_top"] = (_TOP[_i], _TOP[_i] - 0.35, _TOP[_i] + 0.35, 0.01)
    PARAMS[f"s{_i}_bottom"] = (_BOT[_i], _BOT[_i] - 0.35, _BOT[_i] + 0.35, 0.01)
    PARAMS[f"s{_i}_half_width"] = (_HW[_i], max(0.05, _HW[_i] - 0.3), _HW[_i] + 0.3, 0.01)
PARAMS.update({
    "round_up":      (2.4, 1.6, 4.0, 0.1),      # 2 is an ellipse, higher is boxier
    "round_down":    (2.5, 1.6, 4.0, 0.1),
    "slab_front_z":  (0.90, 0.0, 2.5, 0.01),
    "slab_half_width": (0.52, 0.35, 0.70, 0.01),
    "slab_bottom":   (1.55, 1.20, 1.80, 0.01),
    "slab_top":      (1.88, 1.75, 2.05, 0.01),
})
RINGS, POINTS = 40, 40


def check(p: dict) -> bool:
    n = len(STATION_Z)
    return all(p[f"s{i}_top"] > WAIST_Y[i] + 0.03 and p[f"s{i}_bottom"] < WAIST_Y[i] - 0.03 for i in range(n)) and p["slab_top"] > p["slab_bottom"] + 0.05


def build(p: dict) -> dict:
    n = len(STATION_Z)
    cols = [np.array([p[f"s{i}_{k}"] for i in range(n)]) for k in ("top", "bottom", "half_width")]
    zs = np.unique(np.r_[np.linspace(STATION_Z[0], STATION_Z[-1], RINGS), STATION_Z])
    top, bot, hw, waist = [PchipInterpolator(STATION_Z, c)(zs) for c in (*cols, np.array(WAIST_Y))]
    th = (np.arange(POINTS) + 0.5) / POINTS * 2 * np.pi
    c, s = np.cos(th), np.sin(th)
    rings = []
    for z, t, b, w, y0 in zip(zs, top, bot, hw, waist):
        e = np.where(s >= 0, p["round_up"], p["round_down"]); reach = np.where(s >= 0, t - y0, y0 - b)
        rings.append(np.c_[w * np.sign(c) * np.abs(c) ** (2 / e), y0 + reach * np.sign(s) * np.abs(s) ** (2 / e), np.full(POINTS, z)])
    m, k = POINTS, len(zs)
    verts = np.vstack(rings + [[0, waist[0], zs[0]], [0, waist[-1], zs[-1]]])
    faces = []
    for r in range(k - 1):
        for i in range(m):
            a0, a1, b0, b1 = r * m + i, r * m + (i + 1) % m, (r + 1) * m + i, (r + 1) * m + (i + 1) % m
            faces += [[a0, b1, a1], [a0, b0, b1]]
    for i in range(m):
        faces += [[k * m, i, (i + 1) % m], [k * m + 1, (k - 1) * m + (i + 1) % m, (k - 1) * m + i]]
    hull = trimesh.Trimesh(verts, np.array(faces), process=True); hull.fix_normals()
    beam = slab(-p["slab_half_width"], p["slab_half_width"], p["slab_bottom"], p["slab_top"], p["slab_front_z"], SLAB_AFT_Z)
    return {"Hull": hull, "RoofSlab": beam}
