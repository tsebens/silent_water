"""Cliff prototype, fourth approach (#2302): one solid slab carved with exact planes. The face is a tiling of convex
cells over (along, up); every cut is a straight line that splits cells, every cell is a flat facet at its own depth,
and chips are oblique planes. No grid: a slanted cut is one clean edge.

    python cliff4.py <terrain.json> <x0> <z0> <x1> <z1> <out dir> [seed] [style]

Writes `cliff.glb` (bevels in the mesh, edge wear in `COLOR_0`), `seabed.glb`, `rocks/` and `rockfall.json`.
`bake_cliff.py` then unwraps `cliff.glb` and bakes its maps.
"""
import json, os, sys, time
from pathlib import Path
import numpy as np
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "rockgen"))
sys.path.insert(0, str(Path(__file__).parent))
import facet, rockgen
import cliff as C
from cliff3 import field

BASE = dict(batter_deg=5.0, master=(8.0, 22.0), taper=28.0, cuts=16, ledge=(1.0, 4.0), setback=(6.0, 14.0), buttress=(2.0, 5.0),
            bed=(2.0, 7.0), thin=(0.7, 1.4), thin_share=0.3, joint=(6.0, 16.0), inset=0.3, tilt=(0.04, 0.05),
            weak_share=0.0, weak=(0.5, 1.4), cracks=5, guide_smooth=12.0, mix=0, columns=0, bend=1.0, chip=0.25, chip_size=(0.3, 1.2), bevel=(0.1, 0.22), flutes=0.0, round=0.0, deep=45.0)
STYLES = {
    "bedded": dict(weak_share=0.45, thin_share=0.45, bed=(2.0, 5.0), joint=(9.0, 24.0)),
    "massive": dict(bed=(5.0, 11.0), thin_share=0.1, joint=(14.0, 34.0), chip=0.9, chip_size=(0.6, 2.6), cuts=11, tilt=(0.07, 0.09), cracks=9),
    "eroded": dict(round=1.0, weak_share=0.3, joint=(10.0, 26.0), cracks=3),
    "fluted": dict(flutes=1.0, bed=(4.0, 9.0), thin_share=0.15, joint=(12.0, 30.0), cracks=6),
    # seamount flanks (run with SCALE=4: one unit here is 4 m there). The face lies back and climbs in tiers.
    "mount": dict(taper=10.0, batter_deg=20.0, cuts=44, setback=(4.0, 10.0), ledge=(1.0, 3.5), weak_share=0.45, thin_share=0.3, joint=(9.0, 28.0),
                  chip=0.9, chip_size=(0.6, 2.6), flutes=1.0, round=1.0, cracks=9, tilt=(0.06, 0.08), mix=1),
    # columnar basalt: thick flows of upright columns, a rubbly band between flows, column tops broken off in steps
    "columnar": dict(taper=10.0, batter_deg=20.0, cuts=30, setback=(4.0, 10.0), ledge=(1.0, 3.5), bed=(9.0, 18.0), thin=(1.2, 2.4), thin_share=0.45,
                     weak_share=0.0, joint=(1.3, 2.3), columns=1, chip=0.35, chip_size=(0.3, 0.9), cracks=2, tilt=(0.02, 0.03),
                     bevel=(0.08, 0.16), inset=0.5, bend=0.25),
    "blend": dict(weak_share=0.45, thin_share=0.3, joint=(9.0, 28.0), chip=0.9, chip_size=(0.6, 2.6), flutes=1.0, round=1.0, cracks=7, tilt=(0.06, 0.08)),
}
sm = lambda x, a, b: np.clip((x - a) / (b - a), 0, 1) ** 2 * (3 - 2 * np.clip((x - a) / (b - a), 0, 1))


def split(p, n, h):
    """A convex polygon cut by the line n.x = h: the part with n.x <= h and the part beyond (either may be None)."""
    d = p @ n - h
    if (d <= 1e-9).all():
        return p, None
    if (d >= -1e-9).all():
        return None, p
    a, b = [], []
    for i in range(len(p)):
        j = (i + 1) % len(p)
        (a if d[i] <= 0 else b).append(p[i])
        if (d[i] < 0) != (d[j] < 0) and abs(d[i] - d[j]) > 1e-12:
            x = p[i] + (p[j] - p[i]) * (d[i] / (d[i] - d[j])); a.append(x); b.append(x)
    return np.array(a), np.array(b)


def area(p):
    return 0.5 * abs(np.dot(p[:, 0], np.roll(p[:, 1], -1)) - np.dot(p[:, 1], np.roll(p[:, 0], -1)))


def thin(p):
    c = p - p.mean(0); w = np.linalg.eigvalsh(c.T @ c / len(p))
    return area(p) < 0.8 or np.sqrt(max(w[0], 0)) < 0.22


def cut(cells, n, h, sel, rng=None, jit=0.0, bev=0.0):
    n = np.asarray(n, float); h = h / np.linalg.norm(n); n = n / np.linalg.norm(n)
    out = []
    for c in cells:
        d = c["p"] @ n - h
        if not (d.min() < -0.35 and d.max() > 0.35 and sel(c)):
            out.append(c); continue
        a, b = split(c["p"], n, h)
        if a is None or b is None or thin(a) or thin(b):
            out.append(c); continue
        for q in (a, b):
            k = dict(c); k["p"] = q
            if rng is not None:
                k["d"] = c["d"] + rng.uniform(0, jit); k["bev"] = max(c["bev"], bev)
            out.append(k)
    return out


def wander(cells, rng, along, a, b, at, trend, kink, step, lo, hi, sel=None, jrng=None, jit=0.0, bev=0.0):
    """A cut that wanders: a chain of straight pieces from a to b along one axis ("u" or "y"), each at its own angle, so
    the line kinks from cell to cell. `at` is where it starts on the other axis; lo..hi is its reach across."""
    x = a; pos = at
    while x < b - 0.5:
        x1 = min(b, x + rng.uniform(*step)); slope = trend + rng.normal(0, kink)
        if along == "u":                               # a bedding-like line: y = pos + slope (u - x)
            n = (-slope, 1.0); h = pos - slope * x
            pick = lambda c, x=x, x1=x1: x <= c["p"][:, 0].mean() < x1 and over(*box_of(c)[2:], lo, hi) > 0.0 and (sel is None or sel(c))
        else:                                          # a joint-like line: u = pos + slope (y - x)
            n = (1.0, -slope); h = pos - slope * x
            pick = lambda c, x=x, x1=x1: x <= c["p"][:, 1].mean() < x1 and over(*box_of(c)[:2], lo, hi) > 0.0 and (sel is None or sel(c))
        cells = cut(cells, n, h, pick, jrng, jit, bev)
        pos += slope * (x1 - x); x = x1
    return cells


def box_of(c):
    return c["p"][:, 0].min(), c["p"][:, 0].max(), c["p"][:, 1].min(), c["p"][:, 1].max()


def over(lo, hi, a, b):
    return max(0.0, min(hi, b) - max(lo, a)) / max(hi - lo, 1e-6)


def build(t, rect, seed=0, style="bedded", bevels=True):
    Q = {**BASE, **STYLES[style]}
    rng = np.random.default_rng(seed); r = np.random.default_rng([seed, sorted(STYLES).index(style)])
    x0, z0, x1, z1 = rect
    xs, zs = np.meshgrid(np.arange(x0, x1, 2.0), np.arange(z0, z1, 2.0))
    gx = (t.y(xs + 1, zs) - t.y(xs - 1, zs)) / 2; gz = (t.y(xs, zs + 1) - t.y(xs, zs - 1)) / 2
    steep = np.degrees(np.arctan(np.hypot(gx, gz))) > C.P["steep_deg"]
    s = 0.6

    # the guide: the terrain's own contour through the middle of the steep band, smoothed. The slab stands along it,
    # so a face that curves round a plateau or a mountain is followed, not cut across.
    def smooth(a, sigma):
        n = max(1, int(3 * sigma)); k_ = np.exp(-0.5 * (np.arange(-n, n + 1) / sigma) ** 2); k_ /= k_.sum()
        return np.stack([np.convolve(np.pad(col, n, mode="edge"), k_, mode="valid") for col in np.atleast_2d(a.T)], -1).reshape(a.shape)
    from contourpy import contour_generator
    hh = t.y(xs, zs); level = float(np.median(hh[steep]))
    lines = contour_generator(x=xs, y=zs, z=hh).lines(level)
    line = max(lines, key=lambda l: np.linalg.norm(np.diff(l, axis=0), axis=1).sum())
    def resample(l, step):
        d_ = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(l, axis=0), axis=1))])
        a_ = np.arange(0, d_[-1], step)
        return np.stack([np.interp(a_, d_, l[:, 0]), np.interp(a_, d_, l[:, 1])], 1)
    line = resample(smooth(resample(line, s), Q["guide_smooth"] / s), s)
    tan_ = np.gradient(line, axis=0); tan_ /= np.linalg.norm(tan_, axis=1, keepdims=True)
    nrm_ = np.stack([tan_[:, 1], -tan_[:, 0]], 1)        # "out of the face" is downslope
    mid_ = line[len(line) // 2]; n_mid = nrm_[len(line) // 2]
    if t.y(*(mid_ + 4 * n_mid)) > t.y(*(mid_ - 4 * n_mid)):
        line = line[::-1]; tan_ = -tan_[::-1]; nrm_ = np.stack([tan_[:, 1], -tan_[:, 0]], 1)
    us = (np.arange(len(line)) - len(line) // 2) * s
    u_lo, u_hi = float(us[0]), float(us[-1])
    udir, vdir, org = tan_[len(line) // 2], nrm_[len(line) // 2], line[len(line) // 2]

    def XZ(u, v):
        """Along the guide and out from it, to the world."""
        f = np.clip((np.asarray(u, float) - u_lo) / s, 0, len(line) - 1.001); i_ = f.astype(int); a_ = (f - i_)[..., None]
        P_ = line[i_] * (1 - a_) + line[i_ + 1] * a_; N_ = nrm_[i_] * (1 - a_) + nrm_[i_ + 1] * a_
        N_ = N_ / np.linalg.norm(N_, axis=-1, keepdims=True)
        over_ = (np.asarray(u, float) - np.clip(np.asarray(u, float), u_lo, u_hi))[..., None]   # past an end: straight on
        return P_ + over_ * (tan_[i_] * (1 - a_) + tan_[i_ + 1] * a_) + np.asarray(v, float)[..., None] * N_

    def UV(x, z):
        """The world to along and out: the nearest point of the guide."""
        q = np.stack([np.asarray(x, float).ravel(), np.asarray(z, float).ravel()], 1); u_ = np.empty(len(q)); v_ = np.empty(len(q))
        sub = line[::4]
        for a_ in range(0, len(q), 4000):
            qq = q[a_:a_ + 4000]
            i_ = np.argmin(((qq[:, None, :] - sub[None, :, :]) ** 2).sum(-1), axis=1) * 4
            for _ in range(2):                           # refine along the tangent
                du_ = ((qq - line[i_]) * tan_[i_]).sum(-1)
                i_ = np.clip(i_ + np.rint(du_ / s).astype(int), 0, len(line) - 1)
            du_ = ((qq - line[i_]) * tan_[i_]).sum(-1)
            u_[a_:a_ + 4000] = us[i_] + du_; v_[a_:a_ + 4000] = ((qq - line[i_]) * nrm_[i_]).sum(-1)
        return u_.reshape(np.shape(x)), v_.reshape(np.shape(x))

    su, sv = UV(xs[steep], zs[steep])
    v_lo, v_hi = float(np.percentile(sv, 1)) - 12, float(np.percentile(sv, 99)) + 12
    vs = np.arange(v_lo, v_hi, 0.5)
    raw = lambda u, v: (lambda p_: t.y(p_[..., 0], p_[..., 1]))(XZ(u, v))
    G0 = np.minimum.accumulate(raw(us[:, None] + 0 * vs[None, :], vs[None, :] + 0 * us[:, None]), axis=1)
    # the foot and the top follow the terrain along the guide. Heights are measured from the foot: `base` is how far
    # the foot at u lies above the lowest stretch, taken off the terrain here and put back on the way out.
    bot_u = smooth(G0[:, -1], 15.0 / s); top_u = smooth(G0[:, 0], 15.0 / s)
    y_bot = float(bot_u.min()); base_u = bot_u - y_bot
    base = lambda u: np.interp(np.asarray(u, float), us, base_u)
    dip = 0.0

    def nat(u, v):
        u = np.asarray(u, float); v = np.asarray(v, float)
        u, v = np.broadcast_arrays(u, v)
        return raw(u, v) - base(u)

    G = G0 - base_u[:, None]
    foot = y_bot - 0.5; y0 = foot - 4.0
    w_end = lambda u: np.clip(np.minimum(np.asarray(u) - u_lo, u_hi - np.asarray(u)) / Q["taper"], 0, 1) ** 0.7
    drop_u = np.maximum(top_u - bot_u, 1.0)
    yq_u = y_bot + 0.2 * drop_u; y_qf = lambda u: np.interp(np.asarray(u, float), us, yq_u)
    y_q = float(np.median(yq_u))
    cr = np.array([vs[min(np.argmax(col < q_), len(vs) - 1)] for col, q_ in zip(G, yq_u)])
    wall_u = smooth(cr, 10.0 / s)
    wall = lambda u: np.interp(np.asarray(u, float), us, wall_u)
    Tu = yq_u + (y_bot + drop_u + 1.5 - yq_u) * w_end(us)   # the top, tapering to the slope at both ends
    T = float(Tu.max())
    tanb = np.tan(np.radians(Q["batter_deg"]))

    # the slab: everything under the top's profile, in as few convex pieces as its valleys allow
    kn = np.unique(np.concatenate([[0], np.arange(0, len(us), int(12.0 / s)), [len(us) - 1]]))
    ku, kT = us[kn], Tu[kn]
    cells = []; a_ = 0
    while a_ < len(ku) - 1:
        b_ = a_ + 1
        while b_ + 1 < len(ku):                          # keep going while the top chain stays convex (turns right)
            e1 = np.array([ku[b_] - ku[b_ - 1], kT[b_] - kT[b_ - 1]]); e2 = np.array([ku[b_ + 1] - ku[b_], kT[b_ + 1] - kT[b_]])
            if e1[0] * e2[1] - e1[1] * e2[0] > 1e-9:
                break
            b_ += 1
        top_chain = [[ku[k_], kT[k_]] for k_ in range(b_, a_ - 1, -1)]
        cells.append(dict(p=np.array([[ku[a_], y0], [ku[b_], y0]] + top_chain), d=0.0, bev=0.0))
        a_ = b_
    anycell = lambda c: True

    # the big shape: blocks broken out from above between master columns, and buttresses
    lifts = [y0]
    while lifts[-1] < T + 6:
        lifts.append(lifts[-1] + rng.uniform(3.0, 7.0))
    cols = [u_lo]
    while cols[-1] < u_hi:
        cols.append(cols[-1] + rng.uniform(*Q["master"]))
    nl, nc = len(lifts) - 1, len(cols) - 1
    rects = []
    for _ in range(4):
        j0 = int(rng.integers(0, nc)); j1 = min(nc, j0 + int(rng.integers(1, 4)))
        rects.append((cols[j0], cols[j1], -1e9, 1e9, rng.uniform(*Q["buttress"])))
    for i in range(Q["cuts"]):
        j0 = int(rng.integers(0, nc)); j1 = min(nc, j0 + int(rng.integers(1, 4)))
        big = rng.random() < 0.35
        kb = int(rng.integers(nl * (0.55 if big else 0.25), nl))
        rects.append((cols[j0], cols[j1], lifts[kb], 1e9, rng.uniform(*(Q["setback"] if big else Q["ledge"]))))
    dens = field(rng)
    for ua, ub, ya, yb, amt in rects:
        lean = rng.normal(0, 0.05, 2)
        iny = lambda c: over(*box_of(c)[2:], ya, yb) > 0.05
        inu = lambda c: over(*box_of(c)[:2], ua, ub) > 0.05
        yl = max(ya, y0)
        for uu in (ua, ub):                            # the sides lean and kink; the ledge runs at a slant
            cells = wander(cells, rng, "y", yl, T + 1, uu, rng.normal(0, 0.12), 0.14, (4.0, 10.0), uu - 6, uu + 6)
        if ya > -1e8:
            cells = wander(cells, rng, "u", ua - 2, ub + 2, ya, rng.normal(0, 0.03), 0.05, (6.0, 14.0), ya - 3, ya + 3)
        for c in cells:
            m = c["p"].mean(0)
            if ua < m[0] < ub and ya < m[1] < yb:
                c["d"] += amt
    # never back under the slope: the room at a height, from the mean slope there
    for c in cells:
        m = c["p"].mean(0)
        c["d"] = min(c["d"], max((m[1] - float(y_qf(m[0]))) * 1.25 + 2.0, 0.0))
    n_big = len(cells)

    # the weathering, each kind with its own strength from place to place
    if style == "blend" or Q["mix"]:
        fs = {q: field(r, n=4, lu=70.0, ly=22.0) for q in "BMEF"}
        W = {q: (lambda u, y, f=f: float(sm(f(u, y), 0.3, 0.72))) for q, f in fs.items()}
    else:
        W = {q: (lambda u, y: 1.0) for q in "BMEF"}
    band = field(r, lu=40.0, ly=9.0); wk = field(r, lu=45.0, ly=8.0)
    beds = [y0]; weak = []
    while beds[-1] < T:
        beds.append(beds[-1] + (r.uniform(*Q["thin"]) if r.random() < Q["thin_share"] else r.uniform(*Q["bed"])))
        weak.append(r.uniform(*Q["weak"]) if r.random() < Q["weak_share"] else 0.0)
    for yb in beds[1:-1]:                              # a bedding plane shows in runs, not end to end
        on = sm(band(us, yb), 0.38, 0.6) > 0.5
        if Q["columns"]:
            on[:] = True                               # a flow's top and bottom run the whole face
        edges = np.flatnonzero(np.diff(np.concatenate([[0], on.astype(int), [0]])))
        for a, b in zip(edges[::2], edges[1::2]):
            ua, ub = us[a], us[min(b, len(us) - 1)]
            if ub - ua < 6:
                continue
            cells = wander(cells, r, "u", ua, ub, yb + r.normal(0, 0.4), r.normal(0, 0.025), 0.05, (5.0, 14.0), yb - 2.5, yb + 2.5, None, r, Q["inset"] * 0.6)
    for c in cells:                                    # weak beds retreat, in stretches
        m = c["p"].mean(0); b = int(np.clip(np.searchsorted(beds, m[1]) - 1, 0, len(weak) - 1))
        hgt = box_of(c)[3] - box_of(c)[2]
        if weak[b] > 0 and hgt < 1.7 * (beds[b + 1] - beds[b]) and wk(m[0], m[1]) > 0.42:
            c["d"] += weak[b] * W["B"](m[0], m[1])
    gi = 0
    while gi < len(beds) - 1:                          # joints, their own set for each group of beds
        gj = min(len(beds) - 1, gi + int(r.integers(1, 5))); ya, yb = beds[gi], beds[gj]; ym = (ya + yb) / 2
        set_lean = r.normal(0, 0.14)                    # the joints of one group lean together
        u = u_lo + r.uniform(0, 8)
        if Q["columns"]:                               # one flow at a time: columns where it is thick, rubble where thin
            gj = gi + 1; ya, yb = beds[gi], beds[gj]; thick = yb - ya > 4.0
            set_lean = r.normal(0, 0.05); u = u_lo + r.uniform(0, 2)
            while u < u_hi:
                if thick:
                    cells = wander(cells, r, "y", ya, yb, u, set_lean + r.normal(0, 0.012), 0.02, (5.0, 9.0), u - 1.5, u + 1.5, None, r, Q["inset"])
                    u += r.uniform(*Q["joint"])
                else:
                    cells = wander(cells, r, "y", ya, yb, u, r.normal(0, 0.3), 0.3, (1.0, 2.0), u - 2, u + 2, None, r, Q["inset"])
                    u += r.uniform(1.5, 5.0)
            if thick:                                  # columns break off at their own heights near the flow's top
                brk = field(r, lu=14.0, ly=30.0)
                new = []
                for c in cells:
                    bx = box_of(c); m_ = c["p"].mean(0)
                    if bx[1] - bx[0] < 3.5 and ya - 0.5 < m_[1] < yb + 0.5 and bx[3] - bx[2] > 0.5 * (yb - ya) and r.random() < 0.75:
                        cutat = yb - (yb - ya) * float(np.clip(r.uniform(0.0, 0.45) * (0.3 + 1.4 * brk(m_[0], ym)), 0.02, 0.6))
                        lo_, hi_ = split(c["p"], np.array([0.0, 1.0]), cutat)
                        if lo_ is not None and hi_ is not None and area(hi_) > 0.3 and area(lo_) > 0.3:
                            new.append({**c, "p": lo_}); new.append({**c, "p": hi_, "d": c["d"] + r.uniform(0.6, 2.2)})
                            continue
                    new.append(c)
                cells = new
            else:
                for c in cells:                        # the rubble band sits back under the columns
                    m_ = c["p"].mean(0)
                    if ya < m_[1] < yb:
                        c["d"] += r.uniform(0.5, 1.6)
            gi = gj
            continue
        while u < u_hi:
            if r.random() < 0.25 + 0.7 * float(dens(u, ym)):
                cells = wander(cells, r, "y", ya, yb, u, set_lean + r.normal(0, 0.08), 0.16, (2.5, 7.0), u - 5, u + 5, None, r, Q["inset"] * 0.6)
            u += r.uniform(*Q["joint"]) * (2.4 - 1.9 * float(dens(u, ym)))
        gi = gj
    for _ in range(Q["cracks"]):                       # long slanted cracks
        u0 = r.uniform(u_lo, u_hi); lean = r.normal(0, 0.3); ya = r.uniform(foot, foot + 10); yb = ya + r.uniform(10, 35)
        cells = wander(cells, r, "y", ya, yb, u0, lean, 0.22, (3.0, 8.0), u0 - 12, u0 + 12, None, r, 0.12, 0.3)
    if Q["flutes"] > 0:                                # runnels: narrow strips set back, where the rock flutes
        f2 = field(r, lu=30.0, ly=20.0)
        fl = lambda c: sm(float(f2(*c["p"].mean(0))), 0.35, 0.6) * W["F"](*c["p"].mean(0)) > 0.5
        u = u_lo + 2
        while u < u_hi - 2:
            wr = r.uniform(0.7, 1.5); dep = r.uniform(0.3, 1.0); lean = r.normal(0, 0.03)
            cells = cut(cells, (1, lean), u, fl); cells = cut(cells, (1, lean), u + wr, fl)
            for c in cells:
                b = box_of(c); m = c["p"].mean(0)
                if b[1] - b[0] < wr + 0.5 and u - 0.2 < m[0] - lean * m[1] < u + wr + 0.2 and fl(c):
                    c["d"] += dep
            u += wr + r.uniform(1.5, 4.5)

    # each cell: a prism with a flat, slightly tilted face; chips off it; bevelled; into the world
    blocks = []
    ccw = lambda p: p if np.dot(p[:, 0], np.roll(p[:, 1], -1)) - np.dot(p[:, 1], np.roll(p[:, 0], -1)) > 0 else p[::-1]
    for c in cells:
        c["p"] = ccw(c["p"]); c["m"] = c["p"].mean(0); span = float(np.sqrt(area(c["p"])))
        lim = 1.0 / max(span, 1.0)
        c["tu"] = float(np.clip(r.normal(0, Q["tilt"][0]), -lim, lim)); c["ty"] = float(np.clip(r.normal(0.015, Q["tilt"][1]), -lim, lim))
    zfront = lambda c, x: -tanb * (x[:, 1] - foot) - c["d"] + c["tu"] * (x[:, 0] - c["m"][0]) + c["ty"] * (x[:, 1] - c["m"][1])
    # which of a cell's edges stand proud of what lies across them
    samp, owner = [], []
    for ci, c in enumerate(cells):
        p = c["p"]
        for i in range(len(p)):
            e = p[(i + 1) % len(p)] - p[i]; nrm = np.array([e[1], -e[0]]) / (np.linalg.norm(e) + 1e-12)
            for f_ in (0.2, 0.5, 0.8):
                samp.append(p[i] + e * f_ + nrm * 0.15); owner.append((ci, i))
    samp = np.array(samp); znb = np.full(len(samp), -1e9)
    for c in cells:
        p = c["p"]; ins = np.ones(len(samp), bool)
        for i in range(len(p)):
            e = p[(i + 1) % len(p)] - p[i]
            ins &= e[0] * (samp[:, 1] - p[i, 1]) - e[1] * (samp[:, 0] - p[i, 0]) >= 0
        if ins.any():
            znb[ins] = zfront(c, samp[ins])
    proud, reach = {}, {}                              # reach: how far back a cell's sides can show (to its deepest
    for (ci, i), x, zn in zip(owner, samp, znb):       # neighbour, with room for the bend); the full depth at the rim
        d_ = zfront(cells[ci], x[None])[0] - zn
        proud[(ci, i)] = min(proud.get((ci, i), 1e9), d_)
        reach[ci] = max(reach.get(ci, 3.0), d_ + 2.5)
    # the cuts are bent: one smooth displacement of the whole face, so every line curves and deflects, long ones most
    def warp(lam, n=5):
        a = r.uniform(0, 6.283, n); ph = r.uniform(0, 6.283, n); k_ = 6.283 / (lam * r.uniform(0.6, 1.6, n))
        return lambda x: sum(np.sin(k_[i] * (x[:, 0] * np.cos(a[i]) + x[:, 1] * np.sin(a[i])) + ph[i]) for i in range(n)) / n * 1.7
    wa, wb, wc, wd = warp(8.0), warp(8.0), warp(22.0), warp(22.0)
    amp = float(os.environ.get("BEND", "1.0")) * Q["bend"]
    bend = lambda x: x + amp * np.stack([0.75 * wa(x) + 1.3 * wc(x), 0.75 * wb(x) + 1.3 * wd(x)], 1)

    def convex(poly):
        q = np.array(poly); e1 = np.roll(q, -1, 0) - q; e2 = np.roll(q, -2, 0) - np.roll(q, -1, 0)
        return bool((e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0] >= -1e-9).all())

    for ci, c in enumerate(cells):
        p = c["p"]; m = c["m"]; span = float(np.sqrt(area(p))); N0 = len(p)
        wm, we = W["M"](m[0], m[1]), W["E"](m[0], m[1])
        bw = min(max(c["bev"], r.uniform(*Q["bevel"])) + 0.45 * Q["round"] * we, span * 0.2)
        nrm0 = []
        big = np.array([[-1e4, -1e4], [1e4, -1e4], [1e4, 1e4], [-1e4, 1e4]]); pe = big
        for i in range(N0):                            # edges wholly hidden by a neighbour reach on under it
            e = p[(i + 1) % N0] - p[i]; nrm = np.array([e[1], -e[0]]) / (np.linalg.norm(e) + 1e-12); nrm0.append(nrm)
            pe, _ = split(pe, nrm, float(p[i] @ nrm) + (bw + 0.12 if proud[(ci, i)] < 0.03 else 0.0))
        pe = ccw(pe); Ne = len(pe)
        src = []                                       # each edge of the grown outline: the cell edge it came from
        for j in range(Ne):
            e = pe[(j + 1) % Ne] - pe[j]; nj = np.array([e[1], -e[0]]) / (np.linalg.norm(e) + 1e-12)
            src.append(int(np.argmax([nj @ x for x in nrm0])))
        bwe = {i: bw * r.uniform(0.7, 1.3) for i in range(N0)}
        pts, of, corner = [], [], []
        for j in range(Ne):                            # subdivide, then bend
            a_, b_ = pe[j], pe[(j + 1) % Ne]; n_ = max(1, int(np.ceil(np.linalg.norm(b_ - a_) / 1.8)))
            for t_ in range(n_):
                pts.append(a_ + (b_ - a_) * t_ / n_); of.append(src[j]); corner.append(t_ == 0)
        P = bend(np.array(pts)); n = len(P); cen = P.mean(0)
        if np.dot(P[:, 0], np.roll(P[:, 1], -1)) - np.dot(P[:, 1], np.roll(P[:, 0], -1)) <= 0:
            continue
        zc = lambda x: zfront(c, x)
        z0 = float(zc(m[None])[0]); L = min(Q["deep"], reach[ci])
        allq = np.column_stack([P - m, zc(P) - z0])
        chips = []                                     # chips come off what stands proud: corners first, then edges
        cs = [P[i] for i in range(n) if corner[i] and proud[(ci, of[i])] > 0.25 and proud[(ci, of[i - 1])] > 0.25]
        es = [P[i] for i in range(n) if not corner[i] and proud[(ci, of[i])] > 0.25]
        targets = []
        if cs and r.random() < Q["chip"] * wm:
            targets.append((cs[int(r.integers(len(cs)))], r.uniform(*Q["chip_size"])))
        if es and r.random() < 0.5 * Q["chip"] * wm:
            targets.append((es[int(r.integers(len(es)))], r.uniform(*Q["chip_size"]) * 0.6))
        if Q["round"] * we > 0.5:
            targets += [(x, r.uniform(0.25, 0.7)) for x in cs]
        for x, size in targets:
            o = x - cen; o = o / (np.linalg.norm(o) + 1e-9) * r.uniform(0.5, 1.0)
            cn = np.array([o[0] + r.normal(0, 0.15), o[1] + r.normal(0, 0.15), r.uniform(0.5, 1.1)]); cn /= np.linalg.norm(cn)
            xq = np.array([x[0] - m[0], x[1] - m[1], float(zc(x[None])[0]) - z0])
            chips.append((cn, float(xq @ cn) - size * min(1.0, span / 6.0)))
        i = 0
        while i < n:                                   # convex pieces: fans from the middle, each as wide as stays convex
            j = i + 1
            while j < n and j - i < n - 1 and convex([cen] + [P[k % n] for k in range(i, j + 2)]):
                j += 1
            idx = [k % n for k in range(i, j + 1)]; i = j
            poly = np.array([cen] + [P[k] for k in idx]); N = len(poly)
            q = np.column_stack([poly - m, zc(poly) - z0]); qb = q.copy(); qb[:, 2] = -L
            fn = np.cross(q[1] - q[0], q[2] - q[0]); fn /= np.linalg.norm(fn)
            f = [{"pts": q, "n": fn, "bevel": False}, {"pts": qb[::-1], "n": np.array([0, 0, -1.0]), "bevel": False}]
            wn = []
            for a_ in range(N):
                b_ = (a_ + 1) % N; e = poly[b_] - poly[a_]; w_ = np.array([e[1], -e[0], 0.0]) / (np.linalg.norm(e) + 1e-12); wn.append(w_)
                f.append({"pts": np.array([q[a_], qb[a_], qb[b_], q[b_]]), "n": w_, "bevel": False})
            inner = [(wn[0], float(q[0] @ wn[0])), (wn[N - 1], float(q[0] @ wn[N - 1]))]
            for cn, ch in chips:
                g = facet.clip(f, cn, ch)
                f = g if len(g) >= 4 else f
            if len(f) < 4:
                continue
            ks = list(dict.fromkeys([(idx[0] - 1) % n] + idx[:-1] + [idx[-1] % n]))
            for k_ in (ks if bevels else []):          # bevel the rim where the edge shows; the next piece's first edge
                o = of[k_]                             # too, so the two pieces meet without a gap
                if proud[(ci, o)] < 0.03:
                    continue
                e = P[(k_ + 1) % n] - P[k_]; w_ = np.array([e[1], -e[0], 0.0]) / (np.linalg.norm(e) + 1e-12)
                bn = fn + w_; bn /= np.linalg.norm(bn)
                qk = np.array([P[k_][0] - m[0], P[k_][1] - m[1], float(zc(P[k_][None])[0]) - z0])
                g = facet.clip(f, bn, float(qk @ bn) - bwe[o] * 0.6, True)
                f = g if len(g) >= 4 else f
            for a_ in (range(2, N - 1) if bevels else []):   # and the upright corners between two edges that show
                k_ = idx[a_ - 1]
                if corner[k_] and proud[(ci, of[k_])] >= 0.03 and proud[(ci, of[k_ - 1])] >= 0.03 and wn[a_ - 1] @ wn[a_] < 0.9:
                    bn = wn[a_ - 1] + wn[a_]; bn /= np.linalg.norm(bn)
                    g = facet.clip(f, bn, float(q[a_] @ bn) - bw * 0.45, True)
                    f = g if len(g) >= 4 else f
            out = []
            for face in f:
                a = face["pts"]
                if len(a) < 3 or (a[:, 2] < -L + 1.0).all():
                    continue
                if any(abs(face["n"] @ nn_) > 0.9999 and (np.abs(a @ nn_ - hh_) < 1e-6).all() for nn_, hh_ in inner):
                    continue                           # a wall between two pieces of the same cell
                u = a[:, 0] + m[0]; y = a[:, 1] + m[1]; v = wall(u) + a[:, 2] + z0
                xz_ = XZ(u, v); w = np.stack([xz_[:, 0], y + base(u), xz_[:, 1]], 1)
                out.append({"pts": w, "bevel": face["bevel"]})
            blocks.append(out)

    # the seabed: cut back to the foot, lying only on broad ledges (the rock's height at each (u, v), from the cells)
    ys = np.arange(y0, T + s, s)
    V = np.full((len(us), len(ys)), -1e9)
    for c in cells:
        p = c["p"]; m = p.mean(0)
        if np.dot(p[:, 0], np.roll(p[:, 1], -1)) - np.dot(p[:, 1], np.roll(p[:, 0], -1)) < 0:
            p = p[::-1]
        b = box_of(c); iu = np.flatnonzero((us >= b[0]) & (us <= b[1])); iy = np.flatnonzero((ys >= b[2]) & (ys <= b[3]))
        if len(iu) == 0 or len(iy) == 0:
            continue
        UU, YY = np.meshgrid(us[iu], ys[iy], indexing="ij"); ins = np.ones(UU.shape, bool)
        for i in range(len(p)):
            e = p[(i + 1) % len(p)] - p[i]
            ins &= e[0] * (YY - p[i, 1]) - e[1] * (UU - p[i, 0]) >= -1e-9
        sub = V[np.ix_(iu, iy)]; sub[ins] = (wall(UU) - tanb * (YY - foot) - c["d"])[ins]; V[np.ix_(iu, iy)] = sub
    H = np.full((len(us), len(vs)), foot); alive = np.ones(H.shape, bool)
    for j in range(len(ys)):
        alive &= vs[None, :] <= V[:, j:j + 1]
        H = np.where(alive, ys[j], H)
    Hp = np.pad(H, ((5, 5), (0, 5)), mode="edge")
    H = np.min([Hp[5 + du:5 + du + H.shape[0], dv:dv + H.shape[1]] for du in range(-5, 6) for dv in (0, 3, 5)], axis=0)
    Vtop = np.array([col[col > -1e8][-1] if (col > -1e8).any() else 1e9 for col in V])

    def carved(u, v):
        u = np.asarray(u, float); v = np.asarray(v, float) + 0 * u
        n = nat(u, v); w = w_end(u)
        iu = np.clip(np.rint((u - us[0]) / s).astype(int), 0, len(us) - 1)
        iv = np.clip(np.rint((v - vs[0]) / 0.5).astype(int), 0, len(vs) - 1)
        lid = H[iu, iv] + 0.35 + np.clip(Vtop[iu] - v, 0, 60) * 0.7
        lid = np.where(H[iu, iv] <= foot, foot + np.clip(5.0 - (v - (wall(u) - 3.0)), 0, 5) * 0.4, lid)
        return n + w * (np.minimum(n, lid) - n)

    class Carved:
        def y(self, x, z):
            u, v = UV(x, z)
            return np.where((u > u_lo) & (u < u_hi) & (v > v_lo - 20) & (v < v_hi + 40), carved(u, v) + base(u), t.y(x, z))

    low = ys < foot + 4.0                              # for the rockfall: the wall's front near its foot, and how much broke away above
    vfront = np.where((V[:, low] > -1e8).any(axis=1), V[:, low].max(axis=1), np.nan)
    cov = V > -1e8
    lost = np.where(cov, wall(us)[:, None] - tanb * (ys[None, :] - foot) - V, 0.0).sum(axis=1) / np.maximum(cov.sum(axis=1), 1)
    return blocks, Carved(), dict(udir=udir, vdir=vdir, XZ=XZ, big=n_big, cells=len(cells), us=us, vfront=vfront, lost=lost, org=org, w_end=w_end(us))


def mesh(blocks, t, rng):
    """Faces to triangles, each face its own vertices (flat). Wear lies on the bevels; faces under the seabed go."""
    verts, tris, wear = [], [], []
    for b in blocks:
        for f in b:
            q = f["pts"]
            if (q[:, 1] < t.y(q[:, 0], q[:, 2]) - 0.3).all():
                continue
            base = len(verts); verts.extend(q)
            wear.extend(rng.uniform(0.55, 1.0, len(q)) if f["bevel"] else np.zeros(len(q)))
            tris += [(base, base + i, base + i + 1) for i in range(1, len(q) - 1)]
    return np.array(verts), np.array(tris, dtype=np.int64), np.array(wear), np.zeros(len(verts))


def rockfall(info, carved, seed):
    """Fallen blocks at the foot, from the free-rock generator: more where more broke away above, big ones close in.
    One mesh here; in the game these are instances of the rock library."""
    rng = np.random.default_rng([seed, 99])
    us, vf, org, udir, vdir = info["us"], info["vfront"], info["org"], info["udir"], info["vdir"]
    ok = ~np.isnan(vf) & (info["w_end"] > 0.35)
    wgt = np.where(ok, 0.25 + info["lost"] / max(float(info["lost"][ok].max()), 1e-6), 0.0); wgt /= wgt.sum()
    lib = {"boulders": [rockgen.make_rock("boulders", i, seed) for i in range(8)], "cobbles": [rockgen.make_rock("cobbles", i, seed) for i in range(6)]}
    # a few slides: clumps under the places that lost the most
    slides = us[rng.choice(len(us), 7, p=wgt)]
    vs = np.arange(-2.0, 26.0, 0.5); pile = np.zeros((len(us), len(vs)))   # the pile's height over the seabed, out from the wall
    du = us[1] - us[0]
    placed, verts, tris, cols, nv = 0, [], [], [], 0
    plan = [("boulders", 70, (3.0, 6.5), 2.0), ("boulders", 420, (1.0, 2.8), 3.0), ("cobbles", 900, (0.35, 1.0), 4.5)]
    for cls, count, size, reach in plan:
        for _ in range(count):
            if rng.random() < 0.55:
                u = float(np.clip(slides[rng.integers(len(slides))] + rng.normal(0, 9.0), us[0], us[-1]))
            else:
                u = float(us[rng.choice(len(us), p=wgt)])
            i = int(np.clip(np.searchsorted(us, u), 0, len(us) - 1))
            if not ok[i]:
                continue
            want = float(rng.uniform(*size)) * (0.6 + 0.4 * rng.random())
            d = want * 0.3 + float(rng.exponential(reach))
            if d > 22:
                continue
            j = int(np.clip((d - vs[0]) / 0.5, 0, len(vs) - 1))
            v = float(np.nanmax(vf[max(i - 3, 0):i + 4])) + d
            ru = max(1, int(want * 0.4 / du)); rv = max(1, int(want * 0.4 / 0.5))
            foot_ = pile[max(i - ru, 0):i + ru + 1, max(j - rv, 0):j + rv + 1]
            lift = float(np.percentile(foot_, 60))
            if lift > 9.0:
                continue
            foot_[:] = np.maximum(foot_, lift + want * 0.45)
            placed += 1
            rock = lib[cls][int(rng.integers(len(lib[cls])))]; m = rock.visual
            ext = float(np.ptp(m.verts, axis=0).max()); sc = want / ext
            yaw = rng.uniform(0, 6.28); tx, tz = rng.normal(0, 0.12 + 0.05 * min(lift, 4.0), 2)
            R = facet.tilt(tx, tz) @ facet.rot_y(yaw)
            x, z = (float(a_) for a_ in info["XZ"](u, v))
            y = float(carved.y(np.array([x]), np.array([z]))[0]) + 0.3 * want + 0.25 + lift * 1.8   # dropped from just above, to settle
            verts.append(dict(rock=rock.name, m=[[float(a) for a in row] for row in (R * sc)], at=[float(x), float(y), float(z)], size=want))
    return verts, [r_ for g in lib.values() for r_ in g]


if __name__ == "__main__":
    t0 = time.time()
    t = C.Terrain(sys.argv[1])
    rect = tuple(float(a) for a in sys.argv[2:6])
    S = float(os.environ.get("SCALE", "1"))            # build a big landform at 1/S and write it out S times larger
    if S != 1:
        real = t
        class Small:
            def y(self, x, z): return real.y(np.asarray(x, float) * S, np.asarray(z, float) * S) / S
        t = Small(); rect = tuple(a / S for a in rect)
    RS = S * float(os.environ.get("ROCK_SCALE", "1" if S == 1 else "0.5"))
    out = Path(sys.argv[6]); out.mkdir(parents=True, exist_ok=True)
    seed = int(sys.argv[7]) if len(sys.argv) > 7 else 0; style = sys.argv[8] if len(sys.argv) > 8 else "bedded"
    blocks, carved, info = build(t, rect, seed, style)
    t1 = time.time()
    c = np.array([(rect[0] + rect[2]) / 2, 0.0, (rect[1] + rect[3]) / 2])
    v, tris, wear, crev = mesh(blocks, carved, np.random.default_rng(seed + 1))
    m = rockgen.Mesh((v - c) * S, tris, ["floor_rock"] * len(tris))
    m.colors = np.stack([wear, crev, np.full(len(v), 0.37), np.full(len(v), 0.3)], 1).astype(np.float32)
    rockgen.write_glb(rockgen.Rock("cliff", m, None, 0, 0), out / "cliff.glb")
    (out / "cliff_hi.glb").unlink(missing_ok=True)
    for k_ in ("normal", "ao", "edges"):
        (out / f"cliff_{k_}.png").unlink(missing_ok=True)   # maps of an older mesh no longer fit
    places, lib = rockfall(info, carved, seed)
    (out / "rocks").mkdir(exist_ok=True)
    for rock in lib:
        rock.convcol = None
        rockgen.write_glb(rock, out / "rocks" / f"{rock.name}.glb")
    for pl in places:
        pl["at"] = [(pl["at"][0] - c[0]) * S, pl["at"][1] * S, (pl["at"][2] - c[2]) * S]
        pl["m"] = [[a * RS for a in row] for row in pl["m"]]; pl["size"] *= RS
    (out / "rockfall.json").write_text(json.dumps(places))
    (out / "rockfall.glb").unlink(missing_ok=True)
    print(f"rockfall: {len(places)} rocks")
    tv, tt = C.terrain_mesh(carved, rect, step=1.0)
    rockgen.write_glb(rockgen.Rock("seabed", rockgen.Mesh((tv - c) * S, tt, ["floor_silt"] * len(tt)), None, 0, 0), out / "seabed.glb")
    (out / "view.txt").write_text(repr({"u": [float(x) for x in info["udir"]], "v": [float(x) for x in info["vdir"]], "ymid": float((v[:, 1].min() + v[:, 1].max()) / 2 * S),
        "c": [float((v[:, 0].mean() - c[0]) * S), float((v[:, 2].mean() - c[2]) * S)]}))
    print(f"face {(info['us'][-1] - info['us'][0]) * S:.0f} m long, {(v[:, 1].max() - v[:, 1].min()) * S:.0f} m tall")
    print(f"{style}: {info['big']} big cells, {info['cells']} cells, {len(tris)} triangles; carve {t1 - t0:.1f}s, mesh {time.time() - t1:.1f}s")
