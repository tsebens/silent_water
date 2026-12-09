"""Exploratory: the side thruster's mount as plain numpy: a round bay draped on the hull's flank (trim ring, recess)
and a rectangular yoke frame standing off it. Needs the hull fit, because the bay follows the flank's surface.

build(M, P) -> {part: (verts Nx3, quads Mx4)} in the sub frame, starboard side; mirror x for port.
"""
import math

import numpy as np

import shape as S
from shape import grid_quads

DEFAULTS = {
    # the bay, on the flank
    "bay_z": -0.9, "bay_y": 0.56,        # centre (sub frame); x comes from the hull surface
    "ring_r": 1.32, "ring_v_ratio": 1.0, "inner_ratio": 0.82, # outer radius of the trim ring; recess radius as a fraction of it
    "ring_proud": 0.03, "recess_depth": 0.25,   # assumed: not readable from this view
    # the yoke frame, in the plane tangent to the flank at the bay centre
    "frame_u": 0.0, "frame_v": 0.0,      # centre offset: u forward along the hull, v up the flank
    "frame_len": 1.6, "frame_h": 1.5,    # outer size along the hull and up the flank
    "frame_roll_deg": 0.0,               # rotation in its plane (+ lifts the forward end)
    "frame_standoff": 0.55,              # assumed: its mid-plane's distance out from the flank, set so the pod
                                         # centred in it clears the hull (this view cannot see it)
    "post_w": 0.12,                      # assumed: square posts from the yoke's corners back to the hull
    "bar_w": 0.14, "bar_t": 0.12,        # assumed bar width and thickness
}


def flank_x(tab, z, y):
    """Starboard hull surface: x at (z, y)."""
    top, bot, hw, fr, n = (S.pchip(tab[:, 0], tab[:, i], z) for i in (1, 2, 3, 4, 5))
    yw = bot + fr * (top - bot)
    h = np.where(y >= yw, top - yw, yw - bot)
    return hw * np.clip(1 - np.abs((y - yw) / h) ** n, 1e-6, None) ** (1 / n)


def bay_frame(M, P):
    """Origin on the flank and an orthonormal frame there: u forward along the hull, v up the flank, n outward."""
    tab = S.curves(P)
    z, y, e = M["bay_z"], M["bay_y"], 0.05
    f = lambda zz, yy: float(flank_x(tab, np.array(zz), np.array(yy)))
    o = np.array([f(z, y), y, z])
    tz = np.array([(f(z + e, y) - f(z - e, y)) / (2 * e), 0.0, 1.0])
    ty = np.array([(f(z, y + e) - f(z, y - e)) / (2 * e), 1.0, 0.0])
    n = np.cross(ty, tz); n /= np.linalg.norm(n)
    if n[0] < 0:
        n = -n
    v = ty - (ty @ n) * n; v /= np.linalg.norm(v)
    u = np.cross(n, v)
    if u[2] > 0:
        u = -u                                   # forward is -z
    return tab, o, u, v, n


def drape(tab, o, u, v, pts_uv, lift):
    """Planar (u, v) offsets from the bay centre, dropped onto the hull along x, then lifted by `lift` along x."""
    p = o + pts_uv[..., :1] * u + pts_uv[..., 1:2] * v
    x = flank_x(tab, p[..., 2], p[..., 1]) + lift
    return np.stack([x, p[..., 1], p[..., 2]], axis=-1)


def circle_uv(r, n=64, v_ratio=1.0):
    q = 2 * np.pi * np.arange(n) / n
    return np.stack([r * np.cos(q), r * v_ratio * np.sin(q)], axis=-1)


def frame_corners(M, o, u, v, n):
    """Outer corners of the yoke, mid-plane: aft_top, fwd_top, fwd_bottom, aft_bottom."""
    r = math.radians(M["frame_roll_deg"])
    fu, fv = math.cos(r) * u + math.sin(r) * v, -math.sin(r) * u + math.cos(r) * v
    c = o + M["frame_u"] * u + M["frame_v"] * v + M["frame_standoff"] * n
    a, b = M["frame_len"] / 2, M["frame_h"] / 2
    return np.array([c - a * fu + b * fv, c + a * fu + b * fv, c + a * fu - b * fv, c - a * fu - b * fv]), c, fu, fv


def box(c, ax, hx, ay, hy, az, hz):
    v = np.array([c + sx * hx * ax + sy * hy * ay + sz * hz * az for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)])
    return v, np.array([(0, 1, 3, 2), (4, 5, 7, 6), (0, 1, 5, 4), (2, 3, 7, 6), (0, 2, 6, 4), (1, 3, 7, 5)])


def build(M, P, nseg=64) -> dict:
    tab, o, u, v, n = bay_frame(M, P)
    R, ri = M["ring_r"], M["ring_r"] * M["inner_ratio"]
    rows = [(R, 0.0), (R, M["ring_proud"]), (ri, M["ring_proud"]), (ri, 0.0)]
    ring = np.concatenate([drape(tab, o, u, v, circle_uv(r, nseg, M["ring_v_ratio"]), lift) for r, lift in rows])
    d = M["recess_depth"]
    rows = [(ri, 0.0), (ri * 0.96, -d), (ri * 0.5, -d), (0.01, -d)]
    recess = np.concatenate([drape(tab, o, u, v, circle_uv(r, nseg, M["ring_v_ratio"]), lift) for r, lift in rows])
    parts = {"mount_ring": (ring, grid_quads(4, nseg)[: 3 * nseg]), "mount_recess": (recess, grid_quads(4, nseg)[: 3 * nseg])}
    _, c, fu, fv = frame_corners(M, o, u, v, n)
    a, b, w, t = M["frame_len"] / 2, M["frame_h"] / 2, M["bar_w"], M["bar_t"] / 2
    bars = [box(c + (b - w / 2) * fv, fu, a, fv, w / 2, n, t), box(c - (b - w / 2) * fv, fu, a, fv, w / 2, n, t),
            box(c + (a - w / 2) * fu, fu, w / 2, fv, b, n, t), box(c - (a - w / 2) * fu, fu, w / 2, fv, b, n, t)]
    parts["mount_frame"] = (np.concatenate([bv for bv, _ in bars]), np.concatenate([bq + 8 * i for i, (_, bq) in enumerate(bars)]))
    # Posts: from each corner of the yoke straight back (along -n) to a little inside the hull's surface.
    posts = []
    for su in (-1, 1):
        for sv in (-1, 1):
            pc = c + su * (a - w / 2) * fu + sv * (b - w / 2) * fv
            lo_x = float(flank_x(tab, np.array(pc[2]), np.array(pc[1]))) - 0.05
            length = max(0.05, (pc[0] - lo_x) / n[0])
            posts.append(box(pc - n * length / 2, fu, M["post_w"] / 2, fv, M["post_w"] / 2, n, length / 2))
    parts["mount_posts"] = (np.concatenate([bv for bv, _ in posts]), np.concatenate([bq + 8 * i for i, (_, bq) in enumerate(posts)]))
    return parts


def landmarks(M, P) -> dict:
    tab, o, u, v, n = bay_frame(M, P)
    return {"ring_outer": drape(tab, o, u, v, circle_uv(M["ring_r"], 720, M["ring_v_ratio"]), M["ring_proud"]),
            "ring_inner": drape(tab, o, u, v, circle_uv(M["ring_r"] * M["inner_ratio"], 720, M["ring_v_ratio"]), M["ring_proud"]),
            "frame": frame_corners(M, o, u, v, n)[0]}


def pod_seat(M, P, slide=0.0):
    """Where a pod centred in the yoke sits: the yoke's centre, slid `slide` forward along the yoke's long side."""
    tab, o, u, v, n = bay_frame(M, P)
    _, c, fu, fv = frame_corners(M, o, u, v, n)
    return c + slide * fu


def clearance(M, P, pod_verts) -> float:
    """Smallest gap (m, along x) between pod points and the hull, counting the recess inside the bay."""
    tab, o, u, v, n = bay_frame(M, P)
    surf = flank_x(tab, pod_verts[:, 2], pod_verts[:, 1])
    d = pod_verts - o
    inside = (d @ u) ** 2 + ((d @ v) / M["ring_v_ratio"]) ** 2 < (M["ring_r"] * M["inner_ratio"] * 0.96) ** 2
    return float((pod_verts[:, 0] - (surf - np.where(inside, M["recess_depth"], 0.0))).min())
