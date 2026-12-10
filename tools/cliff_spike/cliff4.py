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

BASE = dict(batter_deg=5.0, master=(8.0, 22.0), taper=28.0, cuts=16, ledge=(1.0, 4.0), setback=(6.0, 14.0), buttress=(2.0, 5.0),
            bed=(2.0, 7.0), thin=(0.7, 1.4), thin_share=0.3, joint=(6.0, 16.0), inset=0.3, tilt=(0.04, 0.05),
            weak_share=0.0, weak=(0.5, 1.4), cracks=5, guide_smooth=12.0, cap=1.5, hug=0.0, min_drop=0, mix=0, columns=0, bend=1.0, chip=0.25, chip_size=(0.3, 1.2), bevel=(0.1, 0.22), flutes=0.0, round=0.0, deep=45.0)
STYLES = {
    "bedded": dict(weak_share=0.45, thin_share=0.45, bed=(2.0, 5.0), joint=(9.0, 24.0)),
    "massive": dict(bed=(5.0, 11.0), thin_share=0.1, joint=(14.0, 34.0), chip=0.9, chip_size=(0.6, 2.6), cuts=11, tilt=(0.07, 0.09), cracks=9),
    "eroded": dict(round=1.0, weak_share=0.3, joint=(10.0, 26.0), cracks=3),
    "fluted": dict(flutes=1.0, bed=(4.0, 9.0), thin_share=0.15, joint=(12.0, 30.0), cracks=6),
    # seamount flanks (run with SCALE=4: one unit here is 4 m there). The face lies back and climbs in tiers.
    "mount": dict(cap=-0.4, hug=0.5, min_drop=(10.0, 22.0), min_angle=(float(os.environ.get('A0', 28)), float(os.environ.get('A1', 38))), taper=10.0, batter_deg=20.0, cuts=44, setback=(4.0, 10.0), ledge=(1.0, 3.5), weak_share=0.45, thin_share=0.3, joint=(9.0, 28.0),
                  chip=0.9, chip_size=(0.6, 2.6), flutes=1.0, round=1.0, cracks=9, tilt=(0.06, 0.08), mix=1),
    # columnar basalt: thick flows of upright columns, a rubbly band between flows, column tops broken off in steps
    "columnar": dict(cap=-0.4, hug=0.5, min_drop=(10.0, 22.0), min_angle=(float(os.environ.get('A0', 28)), float(os.environ.get('A1', 38))), taper=10.0, batter_deg=20.0, cuts=30, setback=(4.0, 10.0), ledge=(1.0, 3.5), bed=(9.0, 18.0), thin=(1.2, 2.4), thin_share=0.45,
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


def build(t, rect, seed=0, style="bedded", bevels=True, SC=1.0, which=0):
    Q = {**BASE, **STYLES[style]}
    rng = np.random.default_rng(seed); r = np.random.default_rng([seed, sorted(STYLES).index(style)])
    x0, z0, x1, z1 = rect
    xs, zs = np.meshgrid(np.arange(x0, x1, 2.0), np.arange(z0, z1, 2.0))
    gx = (t.y(xs + 1, zs) - t.y(xs - 1, zs)) / 2; gz = (t.y(xs, zs + 1) - t.y(xs, zs - 1)) / 2
    steep = np.degrees(np.arctan(np.hypot(gx, gz))) > C.P["steep_deg"]
    s = 0.6

    # the guide: the terrain's own contour through the steep band (its middle, or the height given), smoothed. The slab
    # stands along it, so a face that curves round a plateau is followed, and a contour that closes gives a ring.
    from contourpy import contour_generator
    hh = t.y(xs, zs); level = float(os.environ["LEVEL"]) / SC if os.environ.get("LEVEL") else float(np.median(hh[steep]))
    lines = contour_generator(x=xs, y=zs, z=hh).lines(level)
    lines = sorted(lines, key=lambda l: -np.linalg.norm(np.diff(l, axis=0), axis=1).sum())
    if which >= len(lines) or np.linalg.norm(np.diff(lines[which], axis=0), axis=1).sum() < 60.0:
        return None                                    # no such line, or too short to dress
    line = lines[which]
    closed = bool(np.allclose(line[0], line[-1]))
    def smooth(a, sigma):
        n = max(1, int(3 * sigma)); k_ = np.exp(-0.5 * (np.arange(-n, n + 1) / sigma) ** 2); k_ /= k_.sum()
        pad = lambda col: np.pad(col, n, mode="wrap" if closed else "edge")
        return np.stack([np.convolve(pad(col), k_, mode="valid") for col in np.atleast_2d(a.T)], -1).reshape(a.shape)
    def resample(l, step):
        if closed:
            l = np.concatenate([l, l[:1]])
        d_ = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(l, axis=0), axis=1))])
        n_ = int(d_[-1] / step); a_ = np.arange(n_) * (d_[-1] / n_ if closed else step)
        return np.stack([np.interp(a_, d_, l[:, 0]), np.interp(a_, d_, l[:, 1])], 1)
    if closed:
        line = line[:-1]
    line = resample(smooth(resample(line, s), float(os.environ.get("GS", Q["guide_smooth"])) / s), s)
    def frame(l):
        tn = (np.roll(l, -1, 0) - np.roll(l, 1, 0)) if closed else np.gradient(l, axis=0)
        tn = tn / np.linalg.norm(tn, axis=1, keepdims=True)
        return tn, np.stack([tn[:, 1], -tn[:, 0]], 1)    # "out of the face" is downslope
    tan_, nrm_ = frame(line)
    out_ = np.mean([t.y(*(line[i_] + 4 * nrm_[i_])) - t.y(*(line[i_] - 4 * nrm_[i_])) for i_ in range(0, len(line), max(1, len(line) // 40))])
    if out_ > 0:
        line = line[::-1]; tan_, nrm_ = frame(line)
    n_l = len(line)
    if os.environ.get("GUIDE"):                            # the guide in plan, for checking where it runs
        np.save(os.environ["GUIDE"], np.column_stack([line * SC, nrm_]))
    dn_ = (np.roll(nrm_, -1, 0) - np.roll(nrm_, 1, 0)) if closed else np.gradient(nrm_, axis=0) * 2
    curv = (dn_ * tan_).sum(1) / (2 * float(np.linalg.norm(line[1] - line[0])))   # > 0: lines going back from the guide converge, meeting 1/curv behind it
    if os.environ.get("DEBUG"):
        print("tightest bend: radius", round(1 / max(curv.max(), 1e-9), 1), "behind the guide;", int((curv > 1 / 45.0).sum()), "of", n_l, "samples tighter than 45")
    ds = float(np.linalg.norm(line[1] - line[0]))
    us = np.arange(n_l) * ds if closed else (np.arange(n_l) - n_l // 2) * ds
    u_lo, u_hi = float(us[0]), float(us[-1]) + (ds if closed else 0.0)
    # the room behind each point of the guide, up to where the guide comes round again (the far side of a thin spur):
    # the blocks of the two sides must not run back through each other
    room_b = np.full(n_l, np.inf)
    for i_ in range(n_l):
        w_ = line - line[i_]; far_ = np.abs(us - us[i_]); far_ = np.minimum(far_, (u_hi - u_lo) - far_) if closed else far_
        back_ = -(w_ @ nrm_[i_]); side_ = np.abs(w_ @ tan_[i_])
        ok_ = (far_ > 30.0) & (back_ > 0) & (side_ < 4.0)
        if ok_.any():
            room_b[i_] = back_[ok_].min()
    # stretches of the same guide that face another way and lie close behind (the far side of a spur, the other flank
    # of a sharp nose): blocks run on through them and are trimmed at their face, as the ground would hide them
    D_ = np.linalg.norm(line[:, None, :] - line[None, :, :], axis=-1)
    du_ = np.abs(us[:, None] - us[None, :]); du_ = np.minimum(du_, (u_hi - u_lo) - du_) if closed else du_
    behind_ = -np.einsum("ijk,ik->ij", line[None, :, :] - line[:, None, :], nrm_) > 0   # j lies behind i (not across open water)
    opp = ((nrm_ @ nrm_.T) < 0.5) & (du_ > 6.0) & behind_
    opp_near = (opp & (D_ < Q["deep"] + 40.0)).any(axis=1)
    if os.environ.get("DEBUG"):
        print("room behind the guide: narrowest", round(float(room_b.min()), 1), ";", int((room_b < 2 * Q["deep"]).sum()), "samples with less than twice the full depth")
    Lr = u_hi - u_lo
    udir, vdir, org = tan_[n_l // 2], nrm_[n_l // 2], line[n_l // 2]
    ip = lambda u, arr: np.interp(np.asarray(u, float), us, arr, period=Lr if closed else None)

    def XZ(u, v):
        """Along the guide and out from it, to the world."""
        u = np.asarray(u, float)
        f = (u - u_lo) / ds
        if closed:
            f = np.mod(f, n_l); i_ = f.astype(int) % n_l; i2 = (i_ + 1) % n_l; over_ = 0.0
        else:
            f = np.clip(f, 0, n_l - 1.001); i_ = f.astype(int); i2 = i_ + 1
            over_ = (u - np.clip(u, u_lo, u_hi))[..., None]                 # past an end: straight on
        a_ = (f - i_)[..., None]
        P_ = line[i_] * (1 - a_) + line[i2] * a_; N_ = nrm_[i_] * (1 - a_) + nrm_[i2] * a_
        N_ = N_ / np.linalg.norm(N_, axis=-1, keepdims=True)
        return P_ + over_ * tan_[i_] + np.asarray(v, float)[..., None] * N_

    def UV(x, z):
        """The world to along and out: the nearest point of the guide."""
        q = np.stack([np.asarray(x, float).ravel(), np.asarray(z, float).ravel()], 1); u_ = np.empty(len(q)); v_ = np.empty(len(q))
        sub = line[::4]
        for a_ in range(0, len(q), 4000):
            qq = q[a_:a_ + 4000]
            i_ = np.argmin(((qq[:, None, :] - sub[None, :, :]) ** 2).sum(-1), axis=1) * 4
            for _ in range(2):                           # refine along the tangent
                du_ = ((qq - line[i_]) * tan_[i_]).sum(-1)
                i_ = i_ + np.clip(np.rint(du_ / ds).astype(int), -3, 3)
                i_ = i_ % n_l if closed else np.clip(i_, 0, n_l - 1)
            du_ = ((qq - line[i_]) * tan_[i_]).sum(-1)
            du_ = np.clip(du_, -2 * ds, 2 * ds) if closed else du_
            u_[a_:a_ + 4000] = us[i_] + du_; v_[a_:a_ + 4000] = ((qq - line[i_]) * nrm_[i_]).sum(-1)
        if closed:
            u_ = u_lo + np.mod(u_ - u_lo, Lr)
        return u_.reshape(np.shape(x)), v_.reshape(np.shape(x))

    su, sv = UV(xs[steep], zs[steep])
    near = np.abs(sv) < 90                               # a ring's guide: only the steep ground on its own flank
    v_lo, v_hi = float(np.percentile(sv[near], 1)) - 12, float(np.percentile(sv[near], 99)) + 12
    vs = np.arange(v_lo, v_hi, 0.5)
    raw = lambda u, v: (lambda p_: t.y(p_[..., 0], p_[..., 1]))(XZ(u, v))
    R0 = raw(us[:, None] + 0 * vs[None, :], vs[None, :] + 0 * us[:, None])
    # the foot and the top follow the terrain along the guide: on each line out from it, the steep band through the
    # guide, from where it starts to where it ends
    st = (R0[:, :-1] - R0[:, 1:]) / 0.5 > np.tan(np.radians(14.0))
    j0 = int(np.argmin(np.abs(vs)))
    top_r, bot_r = np.empty(n_l), np.empty(n_l); end_r = np.full(n_l, 0.0); wid_r = np.full(n_l, 1.0)
    for i_ in range(n_l):
        idx = np.flatnonzero(st[i_])
        if len(idx) == 0:
            top_r[i_] = bot_r[i_] = R0[i_, j0]; continue
        a_ = b_ = int(idx[np.argmin(np.abs(idx - j0))])
        for k_ in idx[idx > b_]:
            if k_ - b_ > 16: break                       # a flat of more than 8 m ends the band
            b_ = int(k_)
        for k_ in idx[idx < a_][::-1]:
            if a_ - k_ > 8: break
            a_ = int(k_)
        top_r[i_] = R0[i_, max(a_ - 2, 0)]; bot_r[i_] = R0[i_, min(b_ + 3, len(vs) - 1)]; end_r[i_] = vs[min(b_ + 3, len(vs) - 1)]; wid_r[i_] = vs[min(b_ + 3, len(vs) - 1)] - vs[max(a_ - 2, 0)]
    top_w = smooth(top_r, 15.0 / s); bot_w = smooth(bot_r, 15.0 / s); end_u = smooth(end_r, 15.0 / s)
    if os.environ.get("DEBUG"):
        print("v range", round(v_lo, 1), round(v_hi, 1), "drop raw pct 5/25/50/75/95", np.percentile(top_r - bot_r, [5, 25, 50, 75, 95]).round(1))
    # heights are measured from whichever of the two runs more level (a flat-topped mountain: its rim), so the beds
    # lie level with it; `base` is taken off the terrain here and put back on the way out
    ref = top_w if np.ptp(top_w) < np.ptp(bot_w) else bot_w
    base_u = ref - ref.min()
    base = lambda u: ip(u, base_u)
    dip = 0.0
    top_u, bot_u = top_w - base_u, bot_w - base_u

    def nat(u, v):
        u, v = np.broadcast_arrays(np.asarray(u, float), np.asarray(v, float))
        return raw(u, v) - base(u)

    G = np.minimum.accumulate(R0 - base_u[:, None], axis=1)
    # behind the guide: the lowest the ground gets going back from it (a wall on a ridge has ground falling away behind)
    j0b = int(np.clip(np.searchsorted(vs, 0.0), 0, len(vs) - 1))
    Gb = np.minimum.accumulate((R0 - base_u[:, None])[:, j0b::-1], axis=1)   # column k is v = vs[j0b - k]
    Rb = (R0 - base_u[:, None])[:, j0b::-1]; vsb = vs[j0b::-1]   # the ground going back from the guide, and where
    ft_u = bot_u - 0.5; footf = lambda u: ip(u, ft_u)   # the foot along the guide
    foot = float(ft_u.min()); y0 = foot - 4.0            # the lowest foot: where the batter is measured from
    w_end = (lambda u: np.ones(np.shape(u))) if closed else (lambda u: np.clip(np.minimum(np.asarray(u) - u_lo, u_hi - np.asarray(u)) / Q["taper"], 0, 1) ** 0.7)
    drop_u = np.maximum(top_u - bot_u, 1.0)
    if Q["min_drop"]:                                        # where the ground barely steps down there is no cliff to dress:
        lo_, hi_ = Q["min_drop"]                           # the rock fades out there as it does at an open end
        ang_ = np.degrees(np.arctan2(smooth(top_r - bot_r, 8.0 / s), smooth(np.maximum(wid_r, 0.5), 8.0 / s)))   # how steep the band is
        a0_, a1_ = Q["min_angle"]
        w_drop = smooth(np.clip((drop_u - lo_) / (hi_ - lo_), 0, 1) * np.clip((ang_ - a0_) / (a1_ - a0_), 0, 1), 8.0 / s)
        if os.environ.get("DUMP"):                       # the along-guide profiles, for checking one stretch
            np.savez(os.environ["DUMP"] + "_%d.npz" % which, line=line * SC, us=us, room=room_b, drop=drop_u, ang=ang_, top=top_u, bot=bot_u, w=w_drop)
        if os.environ.get("DEBUG"):
            print("band angle pct 5/25/50/75/95", np.percentile(ang_, [5, 25, 50, 75, 95]).round(0))
        w_open = w_end
        w_end = lambda u, w_open=w_open: w_open(u) * ip(np.asarray(u, float), w_drop)
        if os.environ.get("DEBUG"):
            e4 = np.flatnonzero(np.diff(np.concatenate([[0], (w_drop < 0.5).astype(int), [0]])))
            print("rock fades out at u:", [(round(us[a_], 1), round(us[min(b_, n_l - 1)], 1)) for a_, b_ in zip(e4[::2], e4[1::2])])
    yq_u = bot_u + 0.2 * drop_u; y_qf = lambda u: ip(u, yq_u)
    y_q = float(np.median(yq_u))
    tanb = np.tan(np.radians(Q["batter_deg"]))
    cr = np.array([vs[min(np.argmax(col < q_), len(vs) - 1)] for col, q_ in zip(G, yq_u)])
    wall_u = smooth(cr, 10.0 / s) + tanb * (ft_u - foot)
    wall = lambda u: ip(u, wall_u)
    if os.environ.get("DEBUG"):
        fr_ = wall_u - tanb * (ft_u - 4.0 - foot)                 # the face at its foot, the furthest out it goes
        bad_ = (curv < -1e-4) & (fr_ > 0.7 / np.maximum(-curv, 1e-9))
        print("inward bends: tightest radius", round(1 / max((-curv).max(), 1e-9), 1), "; face out to", round(float(fr_.max()), 1), ";", int(bad_.sum()), "samples where the foot is past 0.7 of the radius")
    Tu = yq_u + (bot_u + drop_u + Q["cap"] - yq_u) * w_end(us)   # the top, tapering to the slope at open ends
    # a wall stands no taller than the ground behind its top. At the head of a side pocket, say, the ground is a ramp well
    # below the level the walls reach elsewhere, and a wall built to that level is a shell standing clear of it: where the
    # ground under and just behind the face does not come up to most of the wall's height the rock fades out, as at an
    # open end. (Not where the wall has two sides, a spur or a ridge: there the far side's face ends it.)
    vt_ = wall_u - tanb * (Tu - foot)
    g_ = np.max([nat(us, np.minimum(vt_ - 8.0 + b_, 0.0)) for b_ in np.arange(0.0, float(np.max(8.0 - vt_)) + 2.0, 2.0)], axis=0)
    r_g = (g_ + Q["cap"] - yq_u) / np.maximum(Tu - yq_u, 1e-6)
    w_g = np.where(np.isfinite(room_b) | (Tu - yq_u < 1.0), 1.0, np.clip((r_g - 0.6) / 0.3, 0, 1))
    w_g = smooth(np.minimum.reduce([np.roll(w_g, k_) if closed else w_g[np.clip(np.arange(n_l) + k_, 0, n_l - 1)] for k_ in range(-8, 9)]), 6.0 / s)
    if os.environ.get("DEBUG"):
        e5 = np.flatnonzero(np.diff(np.concatenate([[0], (w_g < 0.5).astype(int), [0]])))
        print("rock fades out for want of ground behind at u:", [(round(us[a_], 1), round(us[min(b_, n_l - 1)], 1)) for a_, b_ in zip(e5[::2], e5[1::2])])
    w_end = lambda u, w_old=w_end: w_old(u) * ip(np.asarray(u, float), w_g)
    Tu = yq_u + (bot_u + drop_u + Q["cap"] - yq_u) * w_end(us)
    Bu = ft_u - 4.0
    T = float(Tu.max())

    # the slab: everything between the foot's and the top's profiles, in as few convex pieces as they allow
    kn = np.unique(np.concatenate([np.arange(0, n_l, int(12.0 / s)), [n_l - 1]]))
    ku, kT, kB = us[kn], Tu[kn], Bu[kn]
    if closed:
        ku, kT, kB = np.append(ku, u_hi), np.append(kT, kT[0]), np.append(kB, kB[0])
    cells = []; a_ = 0
    turn = lambda x_, y_, b_: (x_[b_] - x_[b_ - 1]) * (y_[b_ + 1] - y_[b_]) - (y_[b_] - y_[b_ - 1]) * (x_[b_ + 1] - x_[b_])
    while a_ < len(ku) - 1:
        b_ = a_ + 1
        while b_ + 1 < len(ku) and turn(ku, kT, b_) <= 1e-9 and turn(ku, kB, b_) >= -1e-9 and ku[b_ + 1] - ku[a_] < 120:
            b_ += 1
        poly = [[ku[k_], kB[k_]] for k_ in range(a_, b_ + 1)] + [[ku[k_], kT[k_]] for k_ in range(b_, a_ - 1, -1)]
        if area(np.array(poly)) > 1.0:
            cells.append(dict(p=np.array(poly), d=0.0, bev=0.0))
        a_ = b_
    if closed:                                           # round a ring the noise must meet itself
        def field(rng_, n=5, lu=60.0, ly=18.0):
            k_ = [(max(1, round(rng_.uniform(0.5, 2.0) / lu * Lr)) / Lr, rng_.uniform(0.5, 2.0) / ly, rng_.uniform(0, 6.28)) for _ in range(n)]
            return lambda u, y: np.clip(0.5 + sum(np.sin(6.28318530718 * (a * (u - u_lo) + b * y) + p_) for a, b, p_ in k_) / (n * 0.9), 0, 1)
    else:
        from cliff3 import field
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
        if Q["hug"] > 0 and G[int(np.clip(np.rint((m[0] - us[0]) / ds), 0, n_l - 1)), 0] >= box_of(c)[3]:   # (where the ground does reach that height)                               # and never far out in front of it near the top, where the gap
            yt = box_of(c)[3]; iu_ = int(np.clip(np.rint((m[0] - us[0]) / ds), 0, n_l - 1))   # would show as a wide flat shelf
            jn = int(np.argmax(G[iu_] < yt)); vn = vs[jn] if G[iu_, jn] < yt else v_hi
            room = float(wall(m[0])) - tanb * (yt - foot) - vn
            below = max(float(ip(m[0], Tu)) - yt, 0.0)
            c["d"] = min(max(c["d"], room - (1.0 + Q["hug"] * below)), max(room, 0.0) + 2.5 + 0.8 * below)   # nor far behind it: no pits in the rim
    # no deep undercut: the rim pulled out to the ground must not overhang a face set far back beneath it (a lid
    # across the top, and the seabed carved out behind it). Top down, a cell sits at most a step behind the one above.
    bx_ = np.array([box_of(c) for c in cells]); o_ = np.argsort(-bx_[:, 3])
    for i_ in np.concatenate([o_, o_]):
        a_, b_, lo_, hi_ = bx_[i_]
        ov_ = np.minimum(bx_[:, 1], b_) - np.maximum(bx_[:, 0], a_)
        up_ = (ov_ > 0.3 * np.minimum(bx_[:, 1] - bx_[:, 0], b_ - a_)) & (bx_[:, 2] > 0.5 * (lo_ + hi_)) & (bx_[:, 2] < hi_ + 4.0)
        up_[i_] = False
        if up_.any():
            cells[i_]["d"] = min(cells[i_]["d"], min(cells[k_]["d"] for k_ in np.flatnonzero(up_)) + 1.5)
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
        u0 = r.uniform(u_lo, u_hi); lean = r.normal(0, 0.3); ya = float(footf(u0)) + r.uniform(0, 10); yb = ya + r.uniform(10, 35)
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
    if closed:
        samp[:, 0] = u_lo + np.mod(samp[:, 0] - u_lo, Lr)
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
        ku_, ky_ = k_ * np.cos(a), k_ * np.sin(a)
        if closed:
            ku_ = np.round(ku_ * Lr / 6.28318530718) * 6.28318530718 / Lr
        return lambda x: sum(np.sin(ku_[i] * (x[:, 0] - u_lo) + ky_[i] * x[:, 1] + ph[i]) for i in range(n)) / n * 1.7
    wa, wb, wc, wd = warp(8.0), warp(8.0), warp(22.0), warp(22.0)
    amp = float(os.environ.get("BEND", "1.0")) * Q["bend"]
    bend = lambda x: x + amp * np.stack([0.75 * wa(x) + 1.3 * wc(x), 0.75 * wb(x) + 1.3 * wd(x)], 1)

    def convex(poly):
        q = np.array(poly); e1 = np.roll(q, -1, 0) - q; e2 = np.roll(q, -2, 0) - np.roll(q, -1, 0)
        return bool((e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0] >= -1e-9).all())

    for ci, c in enumerate(cells):
        xz_ = np.asarray(XZ(c["m"][0], float(wall(c["m"][0])))).ravel()
        if not (rect[0] + 4 < xz_[0] < rect[2] - 4 and rect[1] + 4 < xz_[1] < rect[3] - 4):   # past the edge of the area: no ground to meet
            continue
        if float(w_end(np.array([c["m"][0]]))[0]) < 0.25:   # where the rock has faded out, stray pieces would stand alone
            continue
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
        i0_, i1_ = (int(np.clip(np.rint((x_ - us[0]) / ds), 0, n_l - 1)) for x_ in (P[:, 0].min(), P[:, 0].max()))
        cmax = float(curv[i0_:i1_ + 1].max()) if i1_ >= i0_ else float(curv[i0_])
        short = False
        kap_ = float(np.abs(curv[i0_:i1_ + 1]).max()) if i1_ >= i0_ else float(abs(curv[i0_]))
        # a face is carried to the world by its corners, so across a bend it is a chord and stands off the curve the seabed
        # was cut to (a moat behind it round the outside of a hairpin): how wide a strip stays within a quarter unit
        du_bend = max(1.5, np.sqrt(2.0 / (1.0 / kap_ + 30.0)) / kap_) if kap_ > 1e-4 else 1e9
        y_ref = min(box_of(c)[3], float(top_u[i0_:i1_ + 1].min())) - 1.0     # the block is buried behind up to here
        vb_ = -np.inf; vface_ = float(wall(m[0])) + z0
        for iu_ in range(i0_, i1_ + 1):
            k_ = np.flatnonzero((Rb[iu_] < y_ref) & (vsb < vface_ - 1.0))   # going back from the block's own face
            if len(k_):
                vb_ = max(vb_, float(vsb[k_[0]]))
        if np.isfinite(vb_):                           # stop the block where the ground behind falls below it
            Lg_ = max(4.0, float(wall(m[0])) + z0 - vb_ + 1.0)
            short = Lg_ < L; L = min(L, Lg_)
        rb_ = float(room_b[i0_:i1_ + 1].min()) if i1_ >= i0_ else float(room_b[i0_])
        trim_ = bool(opp_near[i0_:i1_ + 1].any()) if i1_ >= i0_ else bool(opp_near[i0_])   # the far side's face will trim this block
        if np.isfinite(rb_) and not trim_:             # half the room behind, less a margin, so the far side's blocks fit too
            Lr_ = max(2.0, 0.45 * rb_ + float(wall(m[0])) + z0)
            short = short or Lr_ < L; L = min(L, Lr_)
        if cmax > 1e-4 and not trim_:                  # round a bend the lines going back close on each other and would cross:
            Lb = max(2.0, 0.7 * (float(wall(m[0])) + z0 + 1.0 / cmax))           # stop well short of where they meet,
            short = short or Lb < L; L = min(L, Lb)                                       # and keep the back, which may then show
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
                if len(a) < 3 or ((a[:, 2] < -L + 1.0).all() and (not short or os.environ.get("NOBACK"))):
                    continue
                if any(abs(face["n"] @ nn_) > 0.9999 and (np.abs(a @ nn_ - hh_) < 1e-6).all() for nn_, hh_ in inner):
                    continue                           # a wall between two pieces of the same cell
                for a in strips(a, du_bend):           # round a tight bend, in strips narrow enough to follow it
                    u = a[:, 0] + m[0]; y = a[:, 1] + m[1]; v = wall(u) + a[:, 2] + z0
                    xz_ = XZ(u, v); w = np.stack([xz_[:, 0], y + base(u), xz_[:, 1]], 1)
                    out.append({"pts": w, "bevel": face["bevel"], "ya": y + base(u), "u0": float(m[0])})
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
    if opp_near.any():                                   # trim what runs on behind an opposing face
        Vf = np.full(V.shape, np.nan)                    # the face at each height, gaps between blocks filled in
        for i_ in range(len(us)):
            ok_ = V[i_] > -1e8
            if ok_.sum() >= 2:
                Vf[i_] = np.interp(ys, ys[ok_], V[i_][ok_], left=np.nan, right=np.nan)
        n_cut = 0
        for bi_, blk in enumerate(blocks):
            if not blk:
                continue
            i0 = int(np.clip(np.rint((blk[0]["u0"] - us[0]) / ds), 0, n_l - 1))
            cand = np.flatnonzero(opp[i0] & (D_[i0] < Q["deep"] + 60.0))
            if len(cand) == 0:
                continue
            kept = []
            for f in blk:
                q = f["pts"]; xz = q[:, [0, 2]]
                j = cand[np.argmin(((xz[:, None, :] - line[cand][None, :, :]) ** 2).sum(-1), axis=1)]
                w_ = xz - line[j]; lat = (w_ * tan_[j]).sum(1); vv = (w_ * nrm_[j]).sum(1)
                iy = np.clip(np.rint((f["ya"] - base_u[j] - ys[0]) / s).astype(int), 0, len(ys) - 1)
                vf = Vf[j, iy]
                sd = np.where(np.isnan(vf) | (np.abs(lat) > 3.0 * ds + 1.0), -1.0, vv - (vf - 1.5))   # > 0: beyond the far face
                if (sd <= 0).all():
                    kept.append(f); continue
                n_cut += 1
                if (sd > 0).all():
                    continue
                o_, ya_ = [], []
                for k_ in range(len(q)):                 # clip the polygon to the part still behind the far face
                    k2 = (k_ + 1) % len(q)
                    if sd[k_] <= 0:
                        o_.append(q[k_]); ya_.append(f["ya"][k_])
                    if (sd[k_] <= 0) != (sd[k2] <= 0):
                        t_ = sd[k_] / (sd[k_] - sd[k2])
                        o_.append(q[k_] + t_ * (q[k2] - q[k_])); ya_.append(f["ya"][k_] + t_ * (f["ya"][k2] - f["ya"][k_]))
                if len(o_) >= 3:
                    kept.append({"pts": np.array(o_), "bevel": f["bevel"], "ya": np.array(ya_), "u0": f["u0"]})
            blocks[bi_] = kept
        if os.environ.get("DEBUG"):
            print("trimmed at an opposing face:", n_cut, "faces")
    H = np.repeat(ft_u[:, None], len(vs), axis=1); alive = np.ones(H.shape, bool)
    Vm = np.maximum.accumulate(V[:, ::-1], axis=1)[:, ::-1]   # a pocket with rock standing over it is not open to the seabed:
    for j in range(len(ys)):                              # cutting into it leaves a sheer wall of silt behind the rock above
        has = V[:, j:j + 1] > -1e8                        # a sample that fell between blocks says nothing
        alive &= (vs[None, :] <= Vm[:, j:j + 1]) | ~has
        H = np.where(alive & has, ys[j], H)
    Hp = np.pad(H, ((5, 5), (0, 5)), mode="edge")
    Hraw = H.copy()
    H = np.min([Hp[5 + du:5 + du + H.shape[0], dv:dv + H.shape[1]] for du in range(-5, 6) for dv in (0, 3, 5)], axis=0)
    Vtop = np.array([col[col > -1e8][-1] if (col > -1e8).any() else 1e9 for col in V])

    if os.environ.get("DEBUG"):
        e_ = np.flatnonzero(np.diff(np.concatenate([[0], (Vtop > 1e8).astype(int), [0]])))
        hole_ = np.array([((col < -1e8) & (ys > Bu[i_] + 0.5) & (ys < Tu[i_] - 0.5)).sum() for i_, col in enumerate(V)])
        e2 = np.flatnonzero(np.diff(np.concatenate([[0], (hole_ > 0).astype(int), [0]])))
        print("holes in the rock at u:", [(round(us[a_], 1), round(us[min(b_, len(us) - 1)], 1), int(hole_[a_:b_].max())) for a_, b_ in zip(e2[::2], e2[1::2])])
        print("no rock at u:", [(round(us[a_], 1), round(us[min(b_, len(us) - 1)], 1), "Tu-Bu", round(float((Tu - Bu)[a_:b_].min()), 1), round(float((Tu - Bu)[a_:b_].max()), 1)) for a_, b_ in zip(e_[::2], e_[1::2])])
    if os.environ.get("DUMP"):
        np.savez(os.environ["DUMP"] + "_top%d.npz" % which, V=np.where(V > -1e8, V * SC, np.nan), ys=(ys * SC), base=base_u * SC, us=us, Tu=(Tu + base_u) * SC, Vtop=Vtop * SC, H=(H + base_u[:, None]) * SC, vs=vs * SC, R0=(R0) * SC, ft=(ft_u + base_u) * SC)
    stop_u = np.full(n_l, -1e9)                         # where, going back from the top's front, the ground first falls below the top
    for i_ in range(n_l):
        if Vtop[i_] < 1e8:
            k_ = np.flatnonzero((Rb[i_] < Tu[i_] - 2.5) & (vsb < Vtop[i_] - 2.0))
            if len(k_):
                stop_u[i_] = vsb[k_[0]]
    Vt = np.where(Vtop > 1e8, np.nan, Vtop); Vt = np.where(np.isnan(Vt), np.nanmin(Vt) if np.isfinite(Vt).any() else 0.0, Vt)
    kk_ = np.exp(-0.5 * (np.arange(-9, 10) / 3.0) ** 2); kk_ /= kk_.sum()                 # the top's front, without the jumps from block to block
    Vts = np.convolve(np.pad(Vt, 9, mode="wrap" if closed else "edge"), kk_, mode="valid")

    # the silt banks up behind the top at BANK; where the ground behind stands well above the top it banks more steeply, so
    # that it is back at the ground within a few metres and no wide bowl is dug behind the wall
    bank0 = float(os.environ.get("BANK", 2.5)); reach_ = float(os.environ.get("BANK_REACH", 5.0))
    bank_u = smooth(np.clip((nat(us, Vts - reach_) - Tu) / reach_, bank0, max(bank0, 2.5)), 3.0)

    def carved(u, v, n=None):
        u = np.asarray(u, float); v = np.asarray(v, float) + 0 * u
        n = nat(u, v) if n is None else n; w = w_end(u)
        fu_ = np.clip((u - us[0]) / ds, 0, len(us) - 1); i0 = np.floor(fu_).astype(int); a = fu_ - i0
        i1 = (i0 + 1) % len(us) if closed else np.minimum(i0 + 1, len(us) - 1)
        fv_ = np.clip((v - vs[0]) / 0.5, 0, len(vs) - 1); j0 = np.floor(fv_).astype(int); b = fv_ - j0; j1 = np.minimum(j0 + 1, len(vs) - 1)
        Hh = (H[i0, j0] * (1 - a) + H[i1, j0] * a) * (1 - b) + (H[i0, j1] * (1 - a) + H[i1, j1] * a) * b   # between samples, so no steps
        iu = np.clip(np.rint(fu_).astype(int), 0, len(us) - 1)
        # H is lowered to the lowest rock nearby along the wall, so that no silt shows beside a block. Behind a block's own
        # top edge that would leave the silt at the level of a neighbour whose top stands further back: a moat behind the
        # block, its back in the open. There the silt comes up to the rock of this stretch itself.
        own = v < np.minimum(Vtop[i0], Vtop[i1]) - 1.5
        Hh = np.where(own, np.maximum(Hh, np.minimum(np.minimum(Hraw[i0, j0], Hraw[i0, j1]), np.minimum(Hraw[i1, j0], Hraw[i1, j1]))), Hh)
        vt = Vts[i0] * (1 - a) + Vts[i1] * a
        lid = Hh + 0.35 + np.clip(vt - v, 0, None) * (bank_u[i0] * (1 - a) + bank_u[i1] * a)                          # behind the top's front the silt banks up to the ground as it was
        kb_ = np.clip((vt - v - 8.0) / 10.0, 0, 1); kb_ = kb_ * kb_ * (3 - 2 * kb_)   # and well behind it the ground is left as it was
        lid = lid + kb_ * (np.maximum(n, lid) - lid)
        fu = ft_u[iu]; wf = wall_u[iu] - tanb * (fu - foot)             # the face at its own foot
        lid = np.where(Hh <= fu, fu + np.clip(5.0 - (v - (wf - 3.0)), 0, 5) * 0.4, lid)
        ks_ = np.clip((stop_u[iu] - v) / 4.0, 0, 1)                               # behind where the blocks stop (the ground falls
        lid = lid + ks_ * (np.maximum(n, lid) - lid)                              # away behind a wall on a ridge) nothing is cut
        lid = np.where(Vtop[iu] > 1e8, 1e9, lid)                                  # no rock here: the ground stays
        return n + w * (np.minimum(n, lid) - n)

    if os.environ.get("DEBUG"):
        UU_, VV_ = np.meshgrid(us, vs, indexing="ij"); nn_ = nat(UU_, VV_); cc_ = carved(UU_, VV_, nn_)
        bad = (nn_ - cc_ > 4) & (VV_ < Vts[:, None] - 8)
        iu_b = np.flatnonzero(bad.any(axis=1))
        if len(iu_b):
            e3 = np.flatnonzero(np.diff(np.concatenate([[0], np.isin(np.arange(len(us)), iu_b).astype(int), [0]])))
            for a_, b_ in zip(e3[::2], e3[1::2]):
                i_ = (a_ + b_) // 2; jb = np.flatnonzero(bad[i_]); j_ = jb[len(jb) // 2] if len(jb) else 0
                col = V[i_]; k0 = int(np.searchsorted(ys, Bu[i_] + 0.3)); print("  Bu", round(Bu[i_], 1), "ys0", round(ys[0], 1), "v_lo", round(v_lo, 1), "V up the column:", [(round(ys[k_], 1), round(col[k_], 1)) for k_ in range(max(k0 - 2, 0), len(ys), 12)][:14])
                print("deep cut behind rim: u", round(us[a_], 1), round(us[b_ - 1], 1), "at v", vs[j_], "Vts", round(Vts[i_], 1), "Vtop", round(Vtop[i_], 1), "H", round(H[i_, j_], 1), "ft", round(ft_u[i_], 1), "Tu", round(Tu[i_], 1), "nat", round(nn_[i_, j_], 1), "carved", round(cc_[i_, j_], 1))
    cap = {"H": None}
    class Carved:
        def at(self, u, v, n_):
            e_ = ip(u, end_u)
            k_ = np.clip((e_ + 14 - v) / 10.0, 0, 1) * np.clip((v - (v_lo - 20)) / 10.0, 0, 1)   # the cut eases out towards the edges of
            if not closed:                                                                        # its reach: no step in the open floor
                k_ = k_ * np.clip((u - u_lo) / 8.0, 0, 1) * np.clip((u_hi - u) / 8.0, 0, 1)
            k_ = k_ * k_ * (3 - 2 * k_)
            out_ = np.where(k_ > 0, n_ + k_ * (carved(u, v, n_ - base(u)) + base(u) - n_), n_)
            if cap["H"] is not None:                   # the silt lies no higher than the tops of the rim's slabs
                w_ = ip(u, cap["V"]) - v
                iu_ = np.clip(np.rint((u - us[0]) / ds).astype(int), 0, n_l - 1); iw_ = np.rint(w_ / 0.5).astype(int)
                okc = (iw_ >= 0) & (iw_ < cap["H"].shape[1])
                out_ = np.where(okc, np.minimum(out_, np.maximum(cap["H"][iu_, np.clip(iw_, 0, cap["H"].shape[1] - 1)], out_ - float(os.environ.get("RIM_CLEAR", 3.0)) * (0.4 + 0.6 * np.clip(1.0 - w_ / cap["w"], 0, 1)))), out_)   # no pits further back: a slab deep under the silt there stays under
            return out_

        def y(self, x, z):
            sh = np.shape(x); x = np.asarray(x, float).ravel(); z = np.asarray(z, float).ravel()
            u, v = UV(x, z); n_ = t.y(x, z); out = self.at(u, v, n_)
            if opp_near.any():                         # where two faces of the wall meet (the prow of a spur) the ground is
                i_ = np.clip(np.rint((u - us[0]) / ds).astype(int), 0, n_l - 1)   # cut to both, not only the nearer one
                for i0 in np.unique(i_[opp_near[i_]]):
                    m_ = np.flatnonzero(i_ == i0); cand = np.flatnonzero(opp[i0] & (D_[i0] < Q["deep"] + 60.0))
                    if len(cand) == 0:
                        continue
                    q = np.stack([x[m_], z[m_]], 1)
                    j = cand[np.argmin(((q[:, None, :] - line[cand][None, :, :]) ** 2).sum(-1), axis=1)]
                    w_ = q - line[j]; lat = (w_ * tan_[j]).sum(1); v2 = (w_ * nrm_[j]).sum(1)
                    ok_ = np.abs(lat) < 1.5 * ds + 0.5
                    y2 = self.at(us[j] + lat, v2, n_[m_])
                    out[m_] = np.where(ok_, np.minimum(out[m_], y2), out[m_])
            return out.reshape(sh)

        def d(self, x, z):                             # how far from the guide, for choosing between formations
            u, v = UV(x, z)
            return np.where((u > u_lo) & (u < u_hi), np.abs(v), 1e9)

    # the rim: behind the top of the wall the same rock runs back as a cap of very large slabs, seen from above (RIM = the
    # size of a slab as a share of the wall's height; 0 for none). It is the face laid flat: the tops are bedding planes,
    # level, stepping by whole beds; the joints run on back from the face and along it; edges are bevelled, corners
    # chipped, cracks cross the slabs. It stands a little proud at the rim and goes under the silt further back.
    rim_f = float(os.environ.get("RIM", Q.get("rim", 0)))
    if rim_f > 0:
        rim_w = rim_f * float(np.median(drop_u))
        rr = np.random.default_rng([seed, 77]); n_slab = 0; why = {}
        nz = [(rr.uniform(0, 6.28), rr.uniform(0, 6.28), rr.uniform(0.05, 0.16), rr.uniform(0.05, 0.16)) for _ in range(5)]
        noise = lambda u_, w_: sum(np.sin(u_ * a_ + p_) * np.sin(w_ * b_ + q_) for p_, q_, a_, b_ in nz) / 2.2
        wcap = smooth(np.clip(1.7 * rim_w * (0.8 + 0.3 * np.sin(us * 0.03 + rr.uniform(0, 6.28))), 4.0, None) * w_end(us), 6.0 / s)
        wcap = np.minimum(wcap, np.where(np.isfinite(room_b), np.maximum(0.45 * (room_b + 2 * Vts), 0.0), 1e9))   # a thin spur: each side takes its half
        wcap = np.minimum(wcap, np.where(stop_u > -1e8, np.maximum(0.8 * (Vts - stop_u) - 2.0, 0.0), 1e9))   # on a ridge: only as far as the ground holds up
        wsq = np.full(n_l, 1e9)                          # behind a bend of the wall the ground is squeezed: how far back before it is by half
        for w_ in np.arange(3.0 * rim_w, 0.0, -1.5):
            P_ = XZ(us, Vts - w_); sp = np.linalg.norm(np.diff(P_, axis=0), axis=1) / ds; sp = np.append(sp, sp[-1])
            wsq = np.where(sp < 0.5, w_, wsq)
        wsq = -smooth(-np.minimum(wsq, 3.0 * rim_w), 1.5 / s) if False else np.minimum.reduce([np.roll(wsq, k_) for k_ in range(-3, 4)]) if closed else np.minimum.reduce([wsq[np.clip(np.arange(n_l) + k_, 0, n_l - 1)] for k_ in range(-3, 4)])
        wcap = np.minimum(wcap, 0.8 * wsq)
        top_abs = Tu + base_u; wmax = float(wcap.max()) + 2.0
        bed_h = float(os.environ.get("RIM_BED", 1.4))    # the beds the tops step by
        rows = [0.4]
        while rows[-1] < wmax:
            rows.append(rows[-1] + rr.uniform(0.6, 1.0) * rim_w)
        cc = [{"p": np.array([[u_lo, rows[0]], [u_hi, rows[0]], [u_hi, rows[-1]], [u_lo, rows[-1]]]), "d": 0.0, "bev": 0.0, "row": 0}]
        allc = lambda c: True
        for k_, wk in enumerate(rows[1:-1]):             # the joints along the face
            sl = rr.normal(0, 0.02); cc = cut(cc, (-sl, 1.0), wk - sl * 0.5 * (u_lo + u_hi), allc)
        for c in cc:
            c["row"] = int(np.searchsorted(rows, c["p"][:, 1].mean())) - 1
        for k_ in range(len(rows) - 1):                  # the joints running back from the face, each row its own
            u = u_lo + rr.uniform(0.2, 1.0) * rim_w; wm = 0.5 * (rows[k_] + rows[k_ + 1])
            while u < u_hi - 0.3 * rim_w:
                sl = rr.normal(0, 0.1); cc = cut(cc, (1.0, -sl), u - sl * wm, lambda c, k_=k_: c["row"] == k_)
                u += rr.uniform(0.7, 1.4) * rim_w
        for c in cc:
            c["d"] = rr.uniform(0, 0.25); c["big"] = id(c)
        n_big_c = len(cc)
        for _ in range(int(3.0 * n_big_c)):              # cracks: kinked lines through a few slabs, the sides a little out of step
            if rr.random() < 0.5:
                u0 = rr.uniform(u_lo, u_hi); w0 = rr.uniform(rows[0], rows[-1] * 0.7)
                cc = wander(cc, rr, "y", w0, w0 + rr.uniform(0.5, 1.6) * rim_w, u0, rr.normal(0, 0.25), 0.2, (4.0, 10.0), u0 - 8, u0 + 8, None, rr, 0.35, 0.12)
            else:
                u0 = rr.uniform(u_lo, u_hi); w0 = rr.uniform(rows[0], rows[-1] * 0.8)
                cc = wander(cc, rr, "u", u0, u0 + rr.uniform(0.5, 1.8) * rim_w, w0, rr.normal(0, 0.08), 0.1, (5.0, 12.0), w0 - 6, w0 + 6, None, rr, 0.35, 0.12)
        dip = rr.normal(0, 0.012, 2)                     # one gentle dip for all the beds
        Vcap = smooth(np.minimum(Vts, np.where(np.abs(Vtop) < 1e8, Vtop, Vts) + 0.1), 2.0 / s)   # never out past the top of the face itself
        wback = np.where(stop_u > -1e8, Vts - stop_u - 1.0, 1e9)
        cap["V"] = Vcap
        cap["w"] = 1.3 * rim_w
        capH = np.full((n_l, int(rows[-1] / 0.5) + 2), 1e9); wgrid = np.arange(capH.shape[1]) * 0.5
        big_top = {}
        for c in sorted(cc, key=lambda c: -area(c["p"])):
            q = c["p"]; m_ = q.mean(0); um, wm = float(m_[0]), float(m_[1]); cw = float(ip(um, wcap))
            if wm > cw or area(q) < 3.0:
                why["small"] = why.get("small", 0) + 1; continue
            ext_ = max(float(np.linalg.norm(q[a_] - q[b_])) for a_ in range(len(q)) for b_ in range(a_))
            thin_ = area(q) / ext_; sliver = thin_ < 0.1 * rim_w   # a sliver a crack cut off a slab: flush with the slab, or it stands as a blade
            if np.dot(q[:, 0], np.roll(q[:, 1], -1)) - np.dot(q[:, 1], np.roll(q[:, 0], -1)) < 0:
                q = q[::-1]
            qs = []                                      # more points along the long edges, so the slab follows a bend of the wall
            for a_ in range(len(q)):
                b_ = q[(a_ + 1) % len(q)]; n_e = max(1, int(np.linalg.norm(b_ - q[a_]) / 6.0))
                qs += [q[a_] + (b_ - q[a_]) * t_ / n_e for t_ in range(n_e)]
            q = np.array(qs); q[:, 1] = np.clip(q[:, 1], 0.3, None)
            if (q[:, 1] > ip(q[:, 0], wback)).any():       # it would reach past where the ground falls away behind (a ridge)
                why["ridge"] = why.get("ridge", 0) + 1; continue
            xz = XZ(q[:, 0], ip(q[:, 0], Vcap) - q[:, 1]); cx = xz.mean(0)
            if not (rect[0] + 4 < cx[0] < rect[2] - 4 and rect[1] + 4 < cx[1] < rect[3] - 4):
                why["edge"] = why.get("edge", 0) + 1; continue
            a_w = 0.5 * abs(float(np.dot(xz[:, 0], np.roll(xz[:, 1], -1)) - np.dot(xz[:, 1], np.roll(xz[:, 0], -1))))
            e_w = float(np.linalg.norm(xz[:, None] - xz[None], axis=2).max())
            if float(np.ptp(ip(q[:, 0], Vcap))) > 0.35 * float(np.ptp(q[:, 0])) + 2.0:   # the top of the face swings back here: the slab would shear into an arc
                why["sheared"] = why.get("sheared", 0) + 1; continue
            if (q[:, 1] > ip(q[:, 0], wsq)).any():   # squeezed behind a bend of the wall: thin arcs, not slabs
                why["pinched"] = why.get("pinched", 0) + 1; continue
            uq, vq = UV(xz[:, 0], xz[:, 1]); du_q = np.abs(uq - q[:, 0]); du_q = np.minimum(du_q, Lr - du_q) if closed else du_q
            if (du_q > 5.0).mean() > 0.4:                       # behind a sharp bend of the wall the cap would fold over itself
                why["fold"] = why.get("fold", 0) + 1; continue
            uc, vc = UV(np.array([cx[0]]), np.array([cx[1]]))
            du_c = abs(float(uc[0]) - um); du_c = min(du_c, Lr - du_c) if closed else du_c
            if du_c > 6.0:                               # nearer another stretch of the guide: that stretch's ground
                why["other"] = why.get("other", 0) + 1; continue
            g = np.append(t.y(xz[:, 0], xz[:, 1]), float(t.y(cx[0], cx[1])))
            f_ = float(np.clip(wm / 6.0, 0, 1))          # at the rim the cap sits on the top of the wall, then in the ground
            lift = 1.4 * (1.0 - 1.3 * wm / max(cw, 1e-6)) + 0.6 * float(noise(um, wm))
            want = (1 - f_) * (float(ip(um, top_abs)) + 0.3) + f_ * (float(np.median(g)) + lift)
            top = np.floor(want / bed_h + 0.5) * bed_h - c["d"]   # a bedding plane
            top = min(top, float(g.min()) + 3.5)         # never standing far clear of the ground
            if sliver and c["big"] in big_top:
                top = big_top[c["big"]]
            big_top.setdefault(c["big"], top)
            if top < float(g.max()) - 8.0 or top < float(np.median(g)) - 3.0 or float(g.min()) < float(ip(um, top_abs)) - 6.0 or lift < -1.0:
                why["sunk"] = why.get("sunk", 0) + 1; continue
            if lift > -0.3:                              # this far forward the slab shows: the silt is cleared down to its top
                q0 = c["p"]; b0 = box_of(c)
                iu_ = np.flatnonzero((us >= b0[0]) & (us <= b0[1])); iw_ = np.flatnonzero((wgrid >= b0[2]) & (wgrid <= b0[3]))
                if len(iu_) and len(iw_):
                    UU, WW = np.meshgrid(us[iu_], wgrid[iw_], indexing="ij"); ins = np.ones(UU.shape, bool)
                    sg = 1.0 if (np.dot(q0[:, 0], np.roll(q0[:, 1], -1)) - np.dot(q0[:, 1], np.roll(q0[:, 0], -1))) > 0 else -1.0
                    for a_ in range(len(q0)):
                        e = q0[(a_ + 1) % len(q0)] - q0[a_]
                        ins &= sg * (e[0] * (WW - q0[a_, 1]) - e[1] * (UU - q0[a_, 0])) >= -0.3
                    sub = capH[np.ix_(iu_, iw_)]; sub[ins] = np.minimum(sub[ins], top - 0.3); capH[np.ix_(iu_, iw_)] = sub
            hy = lambda P_: top + (P_ - cx) @ dip
            cen2 = cx; r_mean = float(np.linalg.norm(xz - cen2, axis=1).mean())
            bw = min(max(c["bev"], rr.uniform(*Q["bevel"])) * 2.0, 0.08 * r_mean)
            n_ = len(xz); chip = np.zeros(n_)
            cr2 = lambda e0, e1: abs(e0[0] * e1[1] - e0[1] * e1[0]) / (np.linalg.norm(e0) * np.linalg.norm(e1) + 1e-9)
            real = [a_ for a_ in range(n_) if cr2(xz[a_] - xz[a_ - 1], xz[(a_ + 1) % n_] - xz[a_]) > 0.25]
            for a_ in real:                              # chipped corners, as on the face
                if rr.random() < Q["chip"]:
                    chip[a_] = rr.uniform(*Q["chip_size"]) * 1.5
            topo, ringo = [], []                         # the top's outline (inset by the bevel, corners cut) and the edge below it
            for a_ in range(n_):
                P_ = xz[a_]; inw = (cen2 - P_) / (np.linalg.norm(cen2 - P_) + 1e-9)
                if chip[a_] > 0:
                    e0 = xz[a_ - 1] - P_; e1 = xz[(a_ + 1) % n_] - P_
                    s0 = min(chip[a_], 0.4 * np.linalg.norm(e0)); s1 = min(chip[a_], 0.4 * np.linalg.norm(e1))
                    A0 = P_ + e0 / (np.linalg.norm(e0) + 1e-9) * s0; A1 = P_ + e1 / (np.linalg.norm(e1) + 1e-9) * s1
                    topo += [A0 + inw * bw, A1 + inw * bw]; ringo += [(A0, True), (A1, False)]
                else:
                    topo.append(P_ + inw * bw); ringo.append((P_, False))
            topo = np.array(topo); T3 = np.column_stack([topo[:, 0], hy(topo), topo[:, 1]])
            R2 = np.array([r_[0] for r_ in ringo]); M3 = np.column_stack([R2[:, 0], hy(R2) - bw, R2[:, 1]])
            Lo3 = M3 - np.array([0, 7.0, 0])
            blk = [{"pts": T3[::-1], "bevel": False}]
            for a_ in range(len(T3)):
                b_ = (a_ + 1) % len(T3)
                if ringo[a_][1]:                         # a chip: a slanting face down from the cut corner
                    low_a = M3[a_] - np.array([0, chip_h := float(np.linalg.norm(R2[b_] - R2[a_])) * 0.7, 0]); low_b = M3[b_] - np.array([0, chip_h, 0])
                    mid_ = 0.5 * (low_a + low_b); mid_[[0, 2]] += (np.array([mid_[0], mid_[2]]) - cen2) / (np.linalg.norm(np.array([mid_[0], mid_[2]]) - cen2) + 1e-9) * chip_h * 0.6
                    blk.append({"pts": np.array([T3[a_], T3[b_], M3[b_], M3[a_]]), "bevel": True})
                    blk.append({"pts": np.array([M3[a_], M3[b_], mid_]), "bevel": True})
                    blk.append({"pts": np.array([M3[a_], mid_, Lo3[a_]]), "bevel": False}); blk.append({"pts": np.array([mid_, M3[b_], Lo3[b_]]), "bevel": False})
                    blk.append({"pts": np.array([mid_, Lo3[b_], Lo3[a_]]), "bevel": False})
                else:
                    blk.append({"pts": np.array([T3[a_], T3[b_], M3[b_], M3[a_]]), "bevel": True})
                    blk.append({"pts": np.array([M3[a_], M3[b_], Lo3[b_], Lo3[a_]]), "bevel": False})
            blocks.append(blk); n_slab += 1
        for _ in range(48):                              # around the cleared slabs the silt climbs back as a bank, not a step
            nb = np.minimum.reduce([np.roll(capH, 1, 0) + 0.8 * ds, np.roll(capH, -1, 0) + 0.8 * ds,
                                    np.pad(capH, ((0, 0), (1, 0)), constant_values=1e9)[:, :-1] + 0.4, np.pad(capH, ((0, 0), (0, 1)), constant_values=1e9)[:, 1:] + 0.4])
            if not closed:
                nb[0] = np.minimum(nb[0], 1e9); nb[-1] = np.minimum(nb[-1], 1e9)
            capH = np.minimum(capH, nb)
        cap["H"] = capH
        if os.environ.get("DEBUG"):
            print("rim cap:", n_big_c, "slabs of about", round(rim_w * SC), "m, in", n_slab, "pieces; left out:", why)
    low = (ys[None, :] < ft_u[:, None] + 4.0) & (V > -1e8)   # for the rockfall: the wall's front near its foot, and how much broke away above
    vfront = np.where(low.any(axis=1), np.where(low, V, -1e9).max(axis=1), np.nan)
    cov = V > -1e8
    lost = np.where(cov, wall(us)[:, None] - tanb * (ys[None, :] - foot) - V, 0.0).sum(axis=1) / np.maximum(cov.sum(axis=1), 1)
    if os.environ.get("PROBE"):                          # x0,z0,x1,z1 (units): each stage of the seabed along that line
        pr = [float(a_) / SC for a_ in os.environ["PROBE"].split(",")]; cv_ = Carved()
        for t_ in np.linspace(0, 1, 25):
            x_ = np.array([pr[0] + (pr[2] - pr[0]) * t_]); z_ = np.array([pr[1] + (pr[3] - pr[1]) * t_])
            u_, v_ = UV(x_, z_); n_ = t.y(x_, z_); i_ = int(np.clip(np.rint((u_[0] - us[0]) / ds), 0, n_l - 1))
            print("probe %d: x %.0f z %.0f u %.1f v %.1f nat %.1f | carved %.1f at %.1f y %.1f | Vtop %.1f Vts %.1f Tu %.1f stop %.1f opp_near %s end %.1f" % (
                which, x_[0] * SC, z_[0] * SC, u_[0], v_[0], n_[0] * SC, float(carved(u_, v_, n_ - base(u_))[0] + base(u_)[0]) * SC, float(cv_.at(u_, v_, n_)[0]) * SC, float(cv_.y(x_, z_)[0]) * SC,
                Vtop[i_], Vts[i_], (Tu[i_] + base_u[i_]) * SC, stop_u[i_], bool(opp_near[i_]), float(ip(u_, end_u)[0])))
    return blocks, Carved(), dict(udir=udir, vdir=vdir, XZ=XZ, seam=(XZ(u_lo, 0.0), nrm_[0]), drop=drop_u, closed=closed, big=n_big, cells=len(cells), us=us, vfront=vfront, lost=lost, org=org, w_end=w_end(us))


def strips(a, du):
    """A face (points, x along the wall) cut into strips no wider than du along x."""
    x0, x1 = float(a[:, 0].min()), float(a[:, 0].max())
    if x1 - x0 <= du:
        return [a]
    n = int(np.ceil((x1 - x0) / du)); out = []
    def half(q, h, sg):                                # keep sg * (x - h) <= 0
        r_ = []
        for i in range(len(q)):
            p0, p1 = q[i], q[(i + 1) % len(q)]; d0, d1 = sg * (p0[0] - h), sg * (p1[0] - h)
            if d0 <= 1e-9:
                r_.append(p0)
            if (d0 < -1e-9 and d1 > 1e-9) or (d0 > 1e-9 and d1 < -1e-9):
                r_.append(p0 + (p1 - p0) * (d0 / (d0 - d1)))
        return np.array(r_) if len(r_) >= 3 else None
    for k in range(n):
        q = a
        if k > 0:
            q = half(q, x0 + (x1 - x0) * k / n, -1.0)
        if q is not None and k < n - 1:
            q = half(q, x0 + (x1 - x0) * (k + 1) / n, 1.0)
        if q is not None:
            out.append(q)
    return out


def grounded(blocks, t, pad=0.3, cell=12.0):
    """The blocks that reach the seabed, or touch (by their boxes) a block that does. What is left hangs in the water:
    pieces a trim or a limit cut loose. Returns the kept blocks and how many went."""
    blocks = [b for b in blocks if len(b)]
    if not blocks:
        return blocks, 0
    P = [np.concatenate([f["pts"] for f in b]) for b in blocks]
    lo = np.array([p_.min(0) for p_ in P]) - pad; hi = np.array([p_.max(0) for p_ in P]) + pad
    held = np.array([bool((p_[:, 1] < t.y(p_[:, 0], p_[:, 2]) + 0.1).any()) for p_ in P])
    grid = {}
    for i in range(len(P)):
        for gx in range(int(lo[i, 0] // cell), int(hi[i, 0] // cell) + 1):
            for gz in range(int(lo[i, 2] // cell), int(hi[i, 2] // cell) + 1):
                grid.setdefault((gx, gz), []).append(i)
    todo = list(np.flatnonzero(held))
    while todo:
        i = todo.pop()
        for gx in range(int(lo[i, 0] // cell), int(hi[i, 0] // cell) + 1):
            for gz in range(int(lo[i, 2] // cell), int(hi[i, 2] // cell) + 1):
                for j in grid[(gx, gz)]:
                    if not held[j] and (lo[j] <= hi[i]).all() and (hi[j] >= lo[i]).all():
                        held[j] = True; todo.append(j)
    return [b for b, h in zip(blocks, held) if h], int((~held).sum())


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


ROCKFALL = dict(
    unit=0.35,      # the smallest rock, m; a rock is unit * (1 + k), k drawn from a negative binomial
    r=0.8,          # its shape: higher pushes the whole spread towards larger rocks
    h0=2.0,         # p = h0 / (h0 + height ** power), from the height of the face above: the mean of k is r * height ** power / h0
    power=0.65,     # 1 makes rock size grow in step with height; lower holds the big faces back
    biggest=0.15,   # no rock larger than this share of the face's height
    volume=0.017,   # rock at the foot, m3 per metre of face, per m2 of height (so a face twice as tall sheds four times as much)
    reach=0.11,     # how far out the pile runs, as a share of the height
    most=2600,      # a cap on the number of rocks
)


def rockfall(info, carved, seed, S=1.0):
    """Fallen blocks at the foot, from the free-rock generator: more where more broke away above. Sizes follow a
    negative binomial whose p comes from the height of the face above, so a taller face sheds larger blocks."""
    rng = np.random.default_rng([seed, 99]); K = ROCKFALL
    us, vf = info["us"], info["vfront"]
    hgt = info["drop"] * S                               # metres
    ok = ~np.isnan(vf) & (info["w_end"] > 0.35) & (hgt > 6.0)
    wgt = np.where(ok, (0.25 + info["lost"] / max(float(info["lost"][ok].max()), 1e-6)) * hgt ** 2, 0.0); wgt /= wgt.sum()
    lib = {"boulders": [rockgen.make_rock("boulders", i, seed) for i in range(8)], "cobbles": [rockgen.make_rock("cobbles", i, seed) for i in range(6)]}
    du = us[1] - us[0]
    slides = us[rng.choice(len(us), max(4, int(len(us) * du * S / 90)), p=wgt)]   # clumps under the places that lost the most
    budget = K["volume"] * float((hgt[ok] ** 2).sum()) * du * S
    draws = []
    while budget > 0 and len(draws) < K["most"]:
        if rng.random() < 0.55:
            u = float(slides[rng.integers(len(slides))] + rng.normal(0, 9.0))
            u = float(us[0] + np.mod(u - us[0], us[-1] - us[0] + du)) if info["closed"] else float(np.clip(u, us[0], us[-1]))
        else:
            u = float(us[rng.choice(len(us), p=wgt)])
        i = int(np.clip(np.searchsorted(us, u), 0, len(us) - 1))
        if not ok[i]:
            continue
        h = float(hgt[i]); k = int(rng.negative_binomial(K["r"], K["h0"] / (K["h0"] + h ** K["power"])))
        size = min(K["unit"] * (1 + k), K["biggest"] * h) * (0.85 + 0.3 * rng.random())
        draws.append((size, u, i)); budget -= 0.35 * size ** 3
    draws.sort(reverse=True)                             # the big ones land first, the small fill in round them
    h_max = float(hgt[ok].max()); far = K["reach"] * h_max / S
    vs = np.arange(-2.0, 2.0 + 2.2 * far, 0.5); pile = np.zeros((len(us), len(vs)))   # the pile's height over the seabed, out from the wall
    verts = []
    for size, u, i in draws:
        want = size / S; reach_ = K["reach"] * float(hgt[i]) / S
        d = want * 0.3 + float(rng.exponential(reach_ * (0.35 + 0.65 * min(1.0, 2.0 / max(size, 0.3)) ** 0.5)))
        if d > 2.0 * reach_ + want:
            continue
        j = int(np.clip((d - vs[0]) / 0.5, 0, len(vs) - 1))
        v = float(np.nanmax(vf[max(i - 3, 0):i + 4])) + d
        ru = max(1, int(want * 0.4 / du)); rv = max(1, int(want * 0.4 / 0.5))
        foot_ = pile[max(i - ru, 0):i + ru + 1, max(j - rv, 0):j + rv + 1]
        lift = float(np.percentile(foot_, 60))
        if lift > 0.25 * float(hgt[i]) / S:
            continue
        foot_[:] = np.maximum(foot_, lift + want * 0.45)
        cls = "cobbles" if size < 1.0 else "boulders"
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
    RS = S
    out = Path(sys.argv[6]); out.mkdir(parents=True, exist_ok=True)
    seed = int(sys.argv[7]) if len(sys.argv) > 7 else 0; style = sys.argv[8] if len(sys.argv) > 8 else "bedded"
    # LINES=n dresses the n longest contour lines at the level (both walls of a chasm, say), each its own formation
    built = []
    for k_ in range(int(os.environ.get("LINES", "1"))):
        if os.environ.get("ONLY") and int(os.environ["ONLY"]) != k_:
            continue
        b_ = build(t, rect, seed + 101 * k_, style, SC=S, which=k_)
        if b_ is None:
            break
        built.append(b_)
    blocks = [bl for b_ in built for bl in b_[0]]; info = built[0][2]

    class Carved:                                      # each point takes the cut of the wall it is nearest to: a wall's cut
        def y(self, x, z):                             # in front of its foot must not run on up the far wall of a chasm
            if len(built) == 1:
                return built[0][1].y(x, z)
            n_ = t.y(x, z)
            cut_ = np.array([n_ - b_[1].y(x, z) for b_ in built]); d_ = np.array([b_[1].d(x, z) for b_ in built])
            w_ = np.exp(-(d_ - d_.min(axis=0)) / 4.0); w_ /= w_.sum(axis=0)
            return n_ - (w_ * cut_).sum(axis=0)
    carved = Carved()
    t1 = time.time()
    c = np.array([(rect[0] + rect[2]) / 2, 0.0, (rect[1] + rect[3]) / 2])
    if not os.environ.get("KEEP_LOOSE"):               # the cleanup after everything else: no rock hanging in the water
        n0 = len(blocks); blocks, n_loose = grounded(blocks, carved)
        print(f"cleanup: {n_loose} of {n0} blocks not joined to the seabed removed")
    v, tris, wear, crev = mesh(blocks, carved, np.random.default_rng(seed + 1))
    m = rockgen.Mesh((v - c) * S, tris, ["floor_rock"] * len(tris))
    m.colors = np.stack([wear, crev, np.full(len(v), 0.37), np.full(len(v), 0.3)], 1).astype(np.float32)
    rockgen.write_glb(rockgen.Rock("cliff", m, None, 0, 0), out / "cliff.glb")
    (out / "cliff_hi.glb").unlink(missing_ok=True)
    for k_ in ("normal", "ao", "edges"):
        (out / f"cliff_{k_}.png").unlink(missing_ok=True)   # maps of an older mesh no longer fit
    places, lib = [], []
    for k_, b_ in enumerate(built):
        p_, l_ = rockfall(b_[2], carved, seed + 101 * k_, S)
        for rock in l_:
            rock.name = f"{rock.name}_{k_}" if k_ else rock.name
        for pl in p_:
            pl["rock"] = f"{pl['rock']}_{k_}" if k_ else pl["rock"]
        places += p_; lib += l_
    (out / "rocks").mkdir(exist_ok=True)
    for rock in lib:
        rock.convcol = None
        rockgen.write_glb(rock, out / "rocks" / f"{rock.name}.glb")
    for pl in places:
        pl["at"] = [(pl["at"][0] - c[0]) * S, pl["at"][1] * S, (pl["at"][2] - c[2]) * S]
        pl["m"] = [[a * RS for a in row] for row in pl["m"]]; pl["size"] *= RS
    (out / "rockfall.json").write_text(json.dumps(places))
    (out / "rockfall.glb").unlink(missing_ok=True)
    sz_ = np.sort([pl["size"] for pl in places])
    print(f"rockfall: {len(places)} rocks; size median {sz_[len(sz_) // 2]:.1f} m, 90% under {sz_[int(len(sz_) * 0.9)]:.1f} m, largest {sz_[-1]:.1f} m")
    tv, tt = C.terrain_mesh(carved, rect, step=1.0)
    if os.environ.get("DUMP"):                           # how far the seabed was cut down, for checking where
        np.savez(os.environ["DUMP"] + "_rock.npz", v=(v - c) * S + c * S, tris=tris)
        np.save(os.environ["DUMP"] + "_cut.npy", np.column_stack([tv * S, (t.y(tv[:, 0], tv[:, 2]) - tv[:, 1]) * S]))
    rockgen.write_glb(rockgen.Rock("seabed", rockgen.Mesh((tv - c) * S, tt, ["floor_silt"] * len(tt)), None, 0, 0), out / "seabed.glb")
    (out / "view.txt").write_text(repr({"rect_c": [float(c[0] * S), float(c[2] * S)], "u": [float(x) for x in info["udir"]], "v": [float(x) for x in info["vdir"]], "ymid": float((v[:, 1].min() + v[:, 1].max()) / 2 * S),
        "c": [float((v[:, 0].mean() - c[0]) * S), float((v[:, 2].mean() - c[2]) * S)],
        "seam": [float((info["seam"][0][0] - c[0]) * S), float((info["seam"][0][1] - c[2]) * S), float(info["seam"][1][0]), float(info["seam"][1][1])]}))
    print(f"face {(info['us'][-1] - info['us'][0]) * S:.0f} m long, {(v[:, 1].max() - v[:, 1].min()) * S:.0f} m tall")
    print(f"{style}: {len(built)} formation(s), {sum(b_[2]['big'] for b_ in built)} big cells, {sum(b_[2]['cells'] for b_ in built)} cells, {len(tris)} triangles; carve {t1 - t0:.1f}s, mesh {time.time() - t1:.1f}s")
