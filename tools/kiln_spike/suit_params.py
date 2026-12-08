"""The hard suit's key dimensions (metres; +X forward, +Y up, +Z right), their fit ranges, and a fast outline model:
the same big parts the kiln program builds, as ellipsoids, capsules and boxes, drawn as orthographic silhouettes."""
import math
import numpy as np
from PIL import Image, ImageDraw

# name: (start value, how far the fit may move it either way)
SPEC = {
    "helmet_x": (0.02, 0.06), "helmet_y": (1.815, 0.06), "helmet_r": (0.24, 0.05),
    "chest_x": (0.0, 0.06), "chest_y": (1.33, 0.08), "chest_rx": (0.23, 0.06), "chest_ry": (0.27, 0.05), "chest_rz": (0.31, 0.035),
    "belly_x": (0.01, 0.06), "belly_y": (1.06, 0.08), "belly_rx": (0.225, 0.07), "belly_ry": (0.23, 0.07), "belly_rz": (0.295, 0.07),
    "pelvis_x": (0.0, 0.06), "pelvis_y": (0.9, 0.07), "pelvis_rx": (0.2, 0.07), "pelvis_ry": (0.17, 0.06), "pelvis_rz": (0.285, 0.07),
    "paul_y": (1.545, 0.1), "paul_z": (0.385, 0.1), "paul_w": (0.15, 0.1), "paul_h": (0.2, 0.1), "paul_d": (0.28, 0.1), "paul_tilt": (32.0, 25.0),
    "cap_y": (1.635, 0.08), "cap_z": (0.31, 0.08), "cap_w": (0.2, 0.08),
    "sh_x": (0.0, 0.06), "sh_y": (1.5, 0.07), "sh_z": (0.36, 0.07),
    "el_x": (0.02, 0.1), "el_y": (1.17, 0.08), "el_z": (0.46, 0.08),
    "wr_x": (0.06, 0.12), "wr_y": (0.95, 0.08), "wr_z": (0.5, 0.08),
    "hand_x": (0.08, 0.14), "hand_y": (0.74, 0.08), "hand_z": (0.5, 0.08),
    "r_upper": (0.112, 0.04), "r_fore0": (0.108, 0.04), "r_fore1": (0.094, 0.04), "palm_w": (0.125, 0.05), "palm_d": (0.085, 0.04),
    "hip_y": (0.86, 0.07), "hip_z": (0.175, 0.06), "knee_x": (0.03, 0.1), "knee_y": (0.53, 0.07), "knee_z": (0.205, 0.06),
    "ankle_x": (0.0, 0.12), "ankle_z": (0.215, 0.06),
    "r_thigh0": (0.158, 0.05), "r_thigh1": (0.138, 0.05), "r_shin0": (0.138, 0.05), "r_shin1": (0.122, 0.05), "kneepad_d": (0.09, 0.05),
    "boot_len": (0.4, 0.08), "boot_h": (0.14, 0.05), "boot_w": (0.235, 0.06), "boot_x": (0.06, 0.12),
    "thigh_kx": (0.9, 0.3), "shin_kx": (0.9, 0.3), "arm_kx": (1.0, 0.25),
    "pack_x": (-0.31, 0.08), "pack_y": (1.5, 0.08), "pack_sx": (0.22, 0.09), "pack_sy": (0.52, 0.12), "pack_sz": (0.36, 0.1),
    "packtop_h": (0.09, 0.06), "noz_x": (-0.37, 0.08), "noz_y": (1.16, 0.08), "noz_r": (0.092, 0.04), "noz_len": (0.15, 0.07),
}
START = {k: v[0] for k, v in SPEC.items()}
ANKLE_Y = 0.16
PXM, GROUND_ROW, SIZE = 333.0, 720, (400, 760)


def lerp(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def primitives(P):
    """[(kind, ...)] for the starboard half plus centre parts; the caller mirrors z."""
    out, mir = [], []
    r = P["helmet_r"]; hc = (P["helmet_x"], P["helmet_y"], 0.0)
    out.append(("grp", "helmet")); mir.append(("grp", "helmet"))
    out.append(("ell", hc, (r, 1.03 * r, r)))
    vr = 0.74 * r
    out.append(("ell", (P["helmet_x"] + 0.105, P["helmet_y"] - 0.01, 0.0), (0.9 * vr, vr, vr)))
    out.append(("box", (P["helmet_x"] + 0.13, P["helmet_y"] + 0.81 * r, 0.0), (0.07, 0.045, 0.17), 0.0))
    mir.append(("box", (P["helmet_x"] + 0.11, P["helmet_y"] + 0.01, r + 0.01), (0.08, 0.13, 0.05), 0.0))
    out.append(("grp", "torso")); mir.append(("grp", "torso"))
    for n in ("chest", "belly", "pelvis"):
        out.append(("ell", (P[n + "_x"], P[n + "_y"], 0.0), (P[n + "_rx"], P[n + "_ry"], P[n + "_rz"])))
    out.append(("ell", (0.01 + P["chest_x"], P["chest_y"] + P["chest_ry"] + 0.02, 0.0), (0.215, 0.04, 0.215)))
    out.append(("box", (P["chest_x"] + P["chest_rx"] - 0.045, P["chest_y"] + 0.08, 0.0), (0.09, 0.25, 0.37), 0.0))
    out.append(("box", (P["belly_x"] + P["belly_rx"] - 0.04, P["belly_y"] + 0.07, 0.0), (0.07, 0.17, 0.27), 0.0))
    mir.append(("sph", (P["belly_x"] + P["belly_rx"] + 0.045, P["belly_y"] + 0.11, 0.13 * P["belly_rz"] / 0.295), 0.03))   # belly hose loop
    S = (P["sh_x"], P["sh_y"], P["sh_z"]); E = (P["el_x"], P["el_y"], P["el_z"])
    Wr = (P["wr_x"], P["wr_y"], P["wr_z"]); He = (P["hand_x"], P["hand_y"], P["hand_z"])
    mir.append(("grp", "pauldron"))
    mir.append(("box", (P["sh_x"], P["paul_y"], P["paul_z"]), (P["paul_d"], P["paul_h"], P["paul_w"]), P["paul_tilt"]))
    mir.append(("box", (P["sh_x"], P["cap_y"], P["cap_z"]), (P["paul_d"] - 0.04, 0.07, P["cap_w"]), 14.0))
    mir.append(("grp", "arm"))
    mir.append(("sph", S, P["r_upper"] + 0.018, P["arm_kx"]))
    mir.append(("cyl", lerp(S, E, 0.05), lerp(S, E, 0.9), P["r_upper"], P["r_upper"] * 0.97, P["arm_kx"]))
    mir.append(("sph", E, P["r_upper"], P["arm_kx"]))
    mir.append(("cyl", lerp(E, Wr, 0.18), lerp(E, Wr, 0.95), P["r_fore0"], P["r_fore1"], P["arm_kx"]))
    mir.append(("cyl", lerp(E, Wr, 0.925), lerp(E, Wr, 0.975), P["r_fore1"] + 0.014, P["r_fore1"] + 0.014, P["arm_kx"]))
    mir.append(("grp", "hand"))
    pc = lerp(Wr, He, 0.42)
    mir.append(("box", pc, (P["palm_d"], 0.13, P["palm_w"]), 0.0))
    fc = lerp(Wr, He, 0.68)
    mir.append(("box", (fc[0] + 0.0125, fc[1] - 0.04, fc[2]), (0.05, 0.09, P["palm_w"]), 0.0))
    mir.append(("cap", (pc[0] + 0.03, pc[1], pc[2] - 0.03), (pc[0] + 0.075, pc[1] - 0.045, pc[2] - 0.045), 0.019, 0.016))
    mir.append(("grp", "leg"))
    H = (0.0, P["hip_y"], P["hip_z"]); K = (P["knee_x"], P["knee_y"], P["knee_z"]); A = (P["ankle_x"], ANKLE_Y, P["ankle_z"])
    mir.append(("sph", H, P["r_thigh0"] - 0.003, P["thigh_kx"]))
    mir.append(("cyl", lerp(H, K, 0.1), lerp(H, K, 0.9), P["r_thigh0"], P["r_thigh1"], P["thigh_kx"]))
    mir.append(("sph", K, P["r_thigh1"] + 0.002, P["shin_kx"]))
    mir.append(("box", (K[0] + P["shin_kx"] * P["r_thigh1"] - 0.018, K[1], K[2]), (P["kneepad_d"], 0.2, 0.2), 0.0))
    mir.append(("cyl", lerp(K, A, 0.14), lerp(K, A, 0.95), P["r_shin0"], P["r_shin1"], P["shin_kx"]))
    mir.append(("cyl", lerp(K, A, 0.95), lerp(K, A, 1.0), P["r_shin1"] + 0.006, P["r_shin1"] + 0.006, P["shin_kx"]))
    mir.append(("box", (P["boot_x"], P["boot_h"] / 2 + 0.02, A[2]), (P["boot_len"], P["boot_h"], P["boot_w"]), 0.0))
    mir.append(("box", (P["boot_x"], 0.02, A[2]), (P["boot_len"] + 0.02, 0.04, P["boot_w"] + 0.015), 0.0))
    out.append(("grp", "pack"))
    out.append(("box", (P["pack_x"], P["pack_y"], 0.0), (P["pack_sx"], P["pack_sy"], P["pack_sz"]), 0.0))
    out.append(("box", (P["pack_x"] + 0.01, P["pack_y"] + P["pack_sy"] / 2 + P["packtop_h"] / 2 - 0.015, 0.0), (0.16, P["packtop_h"], 0.27), 0.0))
    mir.append(("grp", "nozzle"))
    d = np.array([-0.28, -1.0, 0.0]); d /= np.linalg.norm(d)
    nz = np.array([P["noz_x"], P["noz_y"], 0.1])
    a, b = nz - d * P["noz_len"] / 2, nz + d * P["noz_len"] / 2
    mir.append(("cyl", tuple(a - d * 0.09), tuple(a), P["noz_r"] * 0.67, P["noz_r"] * 0.67, 1.0))
    mir.append(("cyl", tuple(a), tuple(b), P["noz_r"] * 0.72, P["noz_r"], 1.0))
    return out, mir


def _proj(view, p, dx):
    x, y, z = p
    h = {"front": -z, "side": -x, "back": z}[view]
    return (200 + dx + h * PXM, GROUND_ROW - y * PXM)


def _disc_hull(c0, r0, c1, r1, n=14):
    pts = [(c[0] + r * math.cos(2 * math.pi * i / n), c[1] + r * math.sin(2 * math.pi * i / n)) for c, r in ((c0, r0), (c1, r1)) for i in range(n)]
    return _hull(pts)


def _hull(pts):
    pts = sorted(set(pts))
    if len(pts) < 3:
        return pts
    def half(seq):
        h = []
        for p in seq:
            while len(h) >= 2 and (h[-1][0] - h[-2][0]) * (p[1] - h[-2][1]) - (h[-1][1] - h[-2][1]) * (p[0] - h[-2][0]) <= 0:
                h.pop()
            h.append(p)
        return h
    lo, up = half(pts), half(pts[::-1])
    return lo[:-1] + up[:-1]


def silhouette(P, view, dx=0.0) -> np.ndarray:
    im = Image.new("1", SIZE, 0)
    d = ImageDraw.Draw(im)
    centre, mirrored = primitives(P)
    centre = [i for i in centre if i[0] != "grp"]; mirrored = [i for i in mirrored if i[0] != "grp"]
    items = list(centre)
    for it in mirrored:
        items.append(it)
        if it[0] in ("cap", "cyl"):
            items.append((it[0], (it[1][0], it[1][1], -it[1][2]), (it[2][0], it[2][1], -it[2][2])) + it[3:])
        elif it[0] == "box":
            items.append(("box", (it[1][0], it[1][1], -it[1][2]), it[2], -it[3]))
        else:
            items.append((it[0], (it[1][0], it[1][1], -it[1][2])) + it[2:])
    ax = {"front": 2, "side": 0, "back": 2}[view]
    for it in items:
        if it[0] == "ell":
            c = _proj(view, it[1], dx); rx, ry = it[2][ax] * PXM, it[2][1] * PXM
            d.ellipse([c[0] - rx, c[1] - ry, c[0] + rx, c[1] + ry], fill=1)
        elif it[0] == "sph":
            c = _proj(view, it[1], dx); r = it[2] * PXM
            rh = r * (it[3] if len(it) > 3 and view == "side" else 1.0)
            d.ellipse([c[0] - rh, c[1] - r, c[0] + rh, c[1] + r], fill=1)
        elif it[0] == "cyl":                       # flat-ended, optionally flattened front to back by kx
            kx = it[5] if view == "side" else 1.0
            p0, p1 = _proj(view, it[1], dx), _proj(view, it[2], dx)
            ux, uy = p1[0] - p0[0], p1[1] - p0[1]
            l2 = math.hypot(ux, uy); l3 = math.dist(it[1], it[2]) * PXM
            if l2 < 1e-6:
                continue
            ux, uy = ux / l2, uy / l2
            sn = math.sqrt(max(0.0, 1 - min(1.0, l2 / l3) ** 2))     # how far the axis leans out of the view plane
            pts = []
            for c, r in ((p0, it[3] * PXM * kx), (p1, it[4] * PXM * kx)):
                for i in range(12):
                    t = 2 * math.pi * i / 12
                    pts.append((c[0] - uy * r * math.cos(t) + ux * r * sn * math.sin(t), c[1] + ux * r * math.cos(t) + uy * r * sn * math.sin(t)))
            d.polygon(_hull(pts), fill=1)
        elif it[0] == "cap":
            poly = _disc_hull(_proj(view, it[1], dx), it[3] * PXM, _proj(view, it[2], dx), it[4] * PXM)
            if len(poly) >= 3:
                d.polygon(poly, fill=1)
        elif it[0] == "box":
            c, s, tilt = it[1], it[2], math.radians(it[3])
            pts = []
            for sx in (-1, 1):
                for sy in (-1, 1):
                    for sz in (-1, 1):
                        lx, ly, lz = sx * s[0] / 2, sy * s[1] / 2, sz * s[2] / 2
                        y2 = ly * math.cos(tilt) - lz * math.sin(tilt)          # rotation about X (degrees, right-handed)
                        z2 = ly * math.sin(tilt) + lz * math.cos(tilt)
                        pts.append(_proj(view, (c[0] + lx, c[1] + y2, c[2] + z2), dx))
            d.polygon(_hull(pts), fill=1)
    return np.array(im, bool)
