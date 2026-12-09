"""Exploratory: the scout shell as plain numpy, shared by the fitter (fit.py) and Blender (scout_blender_fit.py).

Sub frame: x starboard, y up, z aft (bow at -z). Everything is quads: build(P) -> {part: (verts Nx3, quads Mx4)}.
"""
import math
from pathlib import Path

import numpy as np

FORWARD_COMPRESS = (0.93, 0.74)   # from the first hand fit: stations ahead of z=0.93 pulled toward it
COLLAR_U = (0.3, 0.6, 0.85, 1.0)  # where the rolled collar is sampled, 0 at the first station, 1 at the lip


def parse(path: Path) -> dict:
    out, cur = {}, None
    for raw in Path(path).read_text().splitlines():
        line = raw.split("#", 1)[0].rstrip()
        if not line.strip():
            continue
        if not line.startswith(" "):
            cur = out.setdefault(line.rstrip(":").strip(), {})
            continue
        k, v = line.strip().split(":", 1)
        v = v.strip()
        try:
            cur[k] = eval(v, {}) if v.startswith("[") else float(v)
        except (NameError, ValueError, SyntaxError):
            cur[k] = v
    return out


def pchip(x, y, xi):
    """Shape-preserving cubic (Fritsch-Carlson); xi may be any shape."""
    x, y, xi = np.asarray(x, float), np.asarray(y, float), np.asarray(xi, float)
    h = np.diff(x)
    d = np.diff(y) / h
    m = np.zeros_like(y)
    m[0], m[-1] = d[0], d[-1]
    for i in range(1, len(x) - 1):
        if d[i - 1] * d[i] > 0:
            w1, w2 = 2 * h[i] + h[i - 1], h[i] + 2 * h[i - 1]
            m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i])
    idx = np.clip(np.searchsorted(x, xi) - 1, 0, len(x) - 2)
    t = (xi - x[idx]) / h[idx]
    return ((2 * t**3 - 3 * t**2 + 1) * y[idx] + (t**3 - 2 * t**2 + t) * h[idx] * m[idx]
            + (-2 * t**3 + 3 * t**2) * y[idx + 1] + (t**3 - t**2) * h[idx] * m[idx + 1])


def defaults(program: Path) -> dict:
    """Starting numbers: the side-profile trace with the first hand fit's adjustments."""
    p = parse(program)
    keys = sorted(p["profile"], key=lambda k: p["profile"][k][0])
    st = np.array([list(p["profile"][k]) + [p["section"][k]] for k in keys], float)
    pivot, k = FORWARD_COMPRESS
    fwd = st[:, 0] < pivot
    st[fwd, 0] = pivot - (pivot - st[fwd, 0]) * k
    return {
        "z": st[:, 0], "top": st[:, 1], "bot": st[:, 2], "hw": st[:, 3], "frac": st[:, 4],
        "exponent": float(p["envelope"]["section_exponent"]),
        "wscale": 1.0, "frac_off": 0.0,
        # collar: the hull rolls in from the first station to a lip (the opening the dome sits in)
        "lip_len": 0.9, "lip_r": 1.85, "lip_cy": -0.11, "lip_hw": 1.6,
        "sweep": 1.4, "sweep_pow": 2.0,     # the opening is cut back this far aft on the flanks (a visor)
        # dome: an ellipsoid; its nose is dome_fwd ahead of the lip, its centre dome_back behind it
        "dome_fwd": 1.0, "dome_back": 1.0,
        "duct_cy": 1.03, "duct_z": 5.25, "duct_d": 2.4, "duct_len": 1.9,
        "deck_z0": -0.7, "deck_z1": 7.1, "deck_hw": 1.25, "deck_top": 3.05, "deck_th": 0.6,
        "bay_z": -1.0, "bay_y": 0.3, "bay_r": 1.4,   # the round side bay (a landmark, not geometry)
    }


def curves(P: dict):
    """Station table with the collar added: columns z, top, bot, hw, frac, exponent."""
    z0, t0, b0 = P["z"][0], P["top"][0], P["bot"][0]
    w0, f0 = P["hw"][0] * P["wscale"], P["frac"][0] + P["frac_off"]
    rows = []
    for u in COLLAR_U[::-1]:
        s, c = math.sin(u * math.pi / 2), math.cos(u * math.pi / 2)
        lt, lb = P["lip_cy"] + P["lip_r"], P["lip_cy"] - P["lip_r"]
        rows.append([z0 - P["lip_len"] * s, lt + (t0 - lt) * c, lb + (b0 - lb) * c,
                     P["lip_hw"] + (w0 - P["lip_hw"]) * c, 0.5 + (f0 - 0.5) * c, 2.0 + (P["exponent"] - 2.0) * c])
    body = np.column_stack([P["z"], P["top"], P["bot"], P["hw"] * P["wscale"],
                            np.clip(P["frac"] + P["frac_off"], 0.2, 0.7), np.full(len(P["z"]), P["exponent"])])
    return np.vstack([np.array(rows), body])


def surface(tab: np.ndarray, z, a):
    """Hull surface points at stations z and angles a (0 = starboard widest line, pi/2 = roof)."""
    top, bot, hw, fr, n = (pchip(tab[:, 0], tab[:, i], z) for i in (1, 2, 3, 4, 5))
    c, s = np.cos(a), np.sin(a)
    yw = bot + fr * (top - bot)
    x = hw * np.sign(c) * np.abs(c) ** (2 / n)
    y = yw + np.where(s >= 0, top - yw, yw - bot) * np.sign(s) * np.abs(s) ** (2 / n)
    return np.stack([x, y, np.broadcast_to(z, x.shape)], axis=-1)


def grid_quads(ns: int, na: int, wrap=True) -> np.ndarray:
    i, j = np.meshgrid(np.arange(ns - 1), np.arange(na if wrap else na - 1), indexing="ij")
    j2 = (j + 1) % na
    return np.stack([i * na + j, i * na + j2, (i + 1) * na + j2, (i + 1) * na + j], axis=-1).reshape(-1, 4)


def seat_dome(P: dict, tab) -> tuple:
    """The glass meets the opening exactly: its height from the lip, its width from the flank at the visor's cut."""
    rz = P["dome_fwd"] + P["dome_back"]
    ay = P["lip_r"] / math.sqrt(max(0.05, 1 - (P["dome_back"] / rz) ** 2))
    hw = float(pchip(tab[:, 0], tab[:, 3], tab[0, 0] + P["sweep"]))
    ax = hw / math.sqrt(max(0.05, 1 - ((P["sweep"] - P["dome_back"]) / rz) ** 2))
    return ax, ay


def build(P: dict, ns=44, na=40) -> dict:
    tab = curves(P)
    z_lip, z_end = tab[0, 0], tab[-1, 0]
    a = 2 * np.pi * np.arange(na) / na
    front = z_lip + P["sweep"] * np.abs(np.cos(a)) ** P["sweep_pow"]      # the visor cut, per column
    t = np.linspace(0.0, 1.0, ns) ** 1.4
    z = front[None, :] + t[:, None] * (z_end - front[None, :])
    hull = surface(tab, z, np.broadcast_to(a, z.shape))
    # Glass: an ellipsoid seated at the lip (top and bottom) and at the visor's cut (flanks). In between, the last
    # 0.8 m of hull before the opening is eased in or out so its edge lies on the glass all the way round.
    ax_d, ay_d = seat_dome(P, tab)
    cz, rz = z_lip + P["dome_back"], P["dome_fwd"] + P["dome_back"]
    axis = np.array([0.0, P["lip_cy"], 0.0])
    e = hull[0] - axis
    q = np.clip(1 - ((front - cz) / rz) ** 2, 0.02, None)
    scale = np.sqrt(q / ((e[:, 0] / ax_d) ** 2 + (e[:, 1] / ay_d) ** 2))
    w = np.clip(1 - (z - front[None, :]) / 0.8, 0, 1) ** 2
    k = 1 + (scale[None, :] - 1) * w
    hull = np.stack([hull[..., 0] * k, axis[1] + (hull[..., 1] - axis[1]) * k, hull[..., 2]], axis=-1)
    edge = hull[0].copy()
    hull = hull.reshape(-1, 3)
    parts = {"hull": (hull, grid_quads(ns, na))}

    # a raised rim along the opening's edge
    out_n = (edge - axis) * np.array([1.0, 1.0, 0.0])
    out_n /= np.linalg.norm(out_n, axis=1, keepdims=True)
    tang = np.roll(edge, -1, 0) - np.roll(edge, 1, 0)
    tang /= np.linalg.norm(tang, axis=1, keepdims=True)
    side = np.cross(tang, out_n)
    nt, rr = 8, P.get("rim_r", 0.07)
    rim = np.concatenate([edge + rr * (math.cos(q) * out_n + math.sin(q) * side) for q in 2 * np.pi * np.arange(nt) / nt])
    rq = np.array([[k * na + j, k * na + (j + 1) % na, ((k + 1) % nt) * na + (j + 1) % na, ((k + 1) % nt) * na + j]
                   for k in range(nt) for j in range(na)])
    parts["rim"] = (rim, rq)
    nr, nd = 16, 40
    ph = np.linspace(0.0, math.radians(120), nr)[:, None]
    th = (2 * np.pi * np.arange(nd) / nd)[None, :]
    dome = np.stack([ax_d * np.sin(ph) * np.cos(th), P["lip_cy"] + ay_d * np.sin(ph) * np.sin(th),
                     cz - rz * np.cos(ph) + 0 * th], axis=-1).reshape(-1, 3)
    parts["dome"] = (dome, grid_quads(nr, nd))

    r, z0, z1, cy = P["duct_d"] / 2, P["duct_z"], P["duct_z"] + P["duct_len"], P["duct_cy"]
    rings = [(z0, r), (z1, r), (z1, r - 0.15), (z0, r - 0.15), (z0, r)]
    duct = np.array([[rr * math.cos(q), cy + rr * math.sin(q), zz] for zz, rr in rings for q in th[0]])
    parts["duct"] = (duct, grid_quads(len(rings), nd))

    hw, y1, y0 = P["deck_hw"], P["deck_top"], P["deck_top"] - P["deck_th"]
    v = np.array([[x, y, zz] for zz in (P["deck_z0"], P["deck_z1"]) for x in (-hw, hw) for y in (y0, y1)])
    parts["deck"] = (v, np.array([(0, 1, 3, 2), (4, 5, 7, 6), (0, 1, 5, 4), (2, 3, 7, 6), (0, 2, 6, 4), (1, 3, 7, 5)]))
    return parts


def landmarks(P: dict) -> dict:
    """Named 3D points that the art shows."""
    tab = curves(P)
    out = {"side_cut": surface(tab, np.array(tab[0, 0] + P["sweep"]), np.array(0.0))}
    top, bot, hw, fr, n = (float(pchip(tab[:, 0], tab[:, i], P["bay_z"])) for i in (1, 2, 3, 4, 5))
    yw = bot + fr * (top - bot)
    def flank(y, z):
        h = (top - yw) if y >= yw else (yw - bot)
        return np.array([hw * max(1e-6, 1 - abs((y - yw) / h) ** n) ** (1 / n), y, z])
    r = P["bay_r"]
    out["bay"] = np.array([flank(P["bay_y"], P["bay_z"]), flank(P["bay_y"], P["bay_z"] - r), flank(P["bay_y"], P["bay_z"] + r),
                           flank(P["bay_y"] + r, P["bay_z"]), flank(P["bay_y"] - r, P["bay_z"])])
    q = 2 * np.pi * np.arange(48) / 48
    out["duct_rim"] = np.stack([P["duct_d"] / 2 * np.cos(q), P["duct_cy"] + P["duct_d"] / 2 * np.sin(q),
                                np.full(48, P["duct_z"] + P["duct_len"])], axis=-1)
    return out


def project(pts, cam: dict, res=(1376, 768)):
    """Blender's pinhole camera (36 mm sensor across the width). Returns pixel xy and depth."""
    p = np.asarray(pts, float)
    b = np.stack([p[..., 2], p[..., 0], p[..., 1]], axis=-1)     # Blender frame: X aft, Y starboard, Z up
    az, el = math.radians(cam["azimuth_deg"]), math.radians(cam["elevation_deg"])
    tgt = np.array(cam["target"], float)
    pos = tgt + cam["distance_m"] * np.array([-math.sin(az) * math.cos(el), math.cos(az) * math.cos(el), math.sin(el)])
    f = (tgt - pos) / np.linalg.norm(tgt - pos)
    r = np.cross(f, [0, 0, 1.0]); r /= np.linalg.norm(r)
    u = np.cross(r, f)
    d = b - pos
    depth = d @ f
    k = cam["focal_mm"] / 36.0
    W, H = res
    return np.stack([W * (0.5 + k * (d @ r) / depth - cam["shift_x"]),
                     H / 2 - W * (k * (d @ u) / depth - cam["shift_y"])], axis=-1), depth
