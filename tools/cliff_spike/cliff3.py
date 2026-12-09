"""Cliff prototype, third approach (#2302): one solid slab. The face is a single surface over (along, up); it starts
as a flat leaning wall and is carved: blocks broken out, then a weathering style. The seabed is cut back to its foot.

    python cliff3.py <terrain.json> <x0> <z0> <x1> <z1> <out dir> [seed] [style]
"""
import os, sys
from pathlib import Path
import numpy as np
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "rockgen"))
sys.path.insert(0, str(Path(__file__).parent))
import rockgen
import cliff as C

BASE = dict(step=0.6, batter_deg=5.0, bed=(2.0, 7.0), thin=(0.7, 1.4), thin_share=0.3, master=(8.0, 22.0), taper=28.0,
            cuts=16, ledge=(1.0, 4.0), setback=(6.0, 14.0), buttress=(2.0, 5.0),
            joint=(6.0, 16.0), bed_groove=(0.1, 0.45), joint_groove=(0.3, 1.0), inset=0.3, tilt=(0.05, 0.07),
            weak_share=0.0, weak=(0.5, 1.4), cracks=5, spalls=0, spall_r=(4.0, 9.0), blur=0.0,
            scoops=0, flutes=0.0, flute_gap=(2.0, 5.0))
STYLES = {
    "bedded": dict(weak_share=0.4, thin_share=0.45, bed=(2.0, 5.0), joint=(9.0, 24.0), joint_groove=(0.2, 0.6), spalls=10),
    "massive": dict(bed=(5.0, 11.0), thin_share=0.1, joint=(14.0, 34.0), bed_groove=(0.05, 0.25), spalls=40, spall_r=(5.0, 13.0),
                    cuts=11, tilt=(0.08, 0.1), cracks=8),
    "eroded": dict(blur=1.6, scoops=70, weak_share=0.3, joint=(10.0, 26.0), bed_groove=(0.2, 0.6), spalls=14, cracks=3),
    "blend": dict(weak_share=0.45, thin_share=0.3, spalls=45, spall_r=(5.0, 13.0), scoops=70, flutes=0.8, blur=1.6, cracks=7,
                  joint=(9.0, 28.0), tilt=(0.07, 0.09)),
    "fluted": dict(flutes=0.75, bed=(4.0, 9.0), thin_share=0.15, bed_groove=(0.05, 0.3), joint=(12.0, 30.0), spalls=14, cracks=6),
}


def field(rng, n=5, lu=60.0, ly=18.0):
    """A smooth 0..1 field over (u, y)."""
    k = [(rng.uniform(0.5, 2.0) / lu, rng.uniform(0.5, 2.0) / ly, rng.uniform(0, 6.28)) for _ in range(n)]
    return lambda u, y: np.clip(0.5 + sum(np.sin(6.28 * (a * u + b * y) + p) for a, b, p in k) / (n * 0.9), 0, 1)


def blur(a, sigma):
    r = int(sigma * 3) + 1; x = np.arange(-r, r + 1); w = np.exp(-x * x / (2 * sigma * sigma)); w /= w.sum()
    for ax in (0, 1):
        pad = [(r, r) if i == ax else (0, 0) for i in (0, 1)]
        a = np.apply_along_axis(lambda m: np.convolve(m, w, "valid"), ax, np.pad(a, pad, mode="edge"))
    return a


def build(t, rect, seed=0, style="bedded"):
    Q = {**BASE, **STYLES[style]}
    Q["step"] = float(os.environ.get("STEP", Q["step"]))
    rng = np.random.default_rng(seed)                  # the structure: the same for every style
    srng = np.random.default_rng([seed, sorted(STYLES).index(style)])
    x0, z0, x1, z1 = rect
    xs, zs = np.meshgrid(np.arange(x0, x1, 2.0), np.arange(z0, z1, 2.0))
    gx = (t.y(xs + 1, zs) - t.y(xs - 1, zs)) / 2; gz = (t.y(xs, zs + 1) - t.y(xs, zs - 1)) / 2
    steep = np.degrees(np.arctan(np.hypot(gx, gz))) > C.P["steep_deg"]
    vdir = -np.array([gx[steep].mean(), gz[steep].mean()]); vdir /= np.linalg.norm(vdir)
    udir = np.array([-vdir[1], vdir[0]]); org = np.array([(x0 + x1) / 2, (z0 + z1) / 2])
    pts = np.stack([xs[steep], zs[steep]], 1) - org
    pu, pv = pts @ udir, pts @ vdir
    u_lo, u_hi = np.percentile(pu, 2), np.percentile(pu, 98)
    v_lo, v_hi = pv.min() - 12, pv.max() + 12
    dip = np.tan(np.radians(rng.uniform(-C.P["dip_deg"], C.P["dip_deg"])))

    def nat(u, v):
        p = org + np.multiply.outer(u, udir) + np.multiply.outer(v, vdir)
        return t.y(p[..., 0], p[..., 1]) - dip * np.asarray(u)

    s = Q["step"]
    us = np.arange(u_lo, u_hi + s, s); vs = np.arange(v_lo, v_hi, 0.5)
    G = np.minimum.accumulate(nat(us[:, None], vs[None, :]), axis=1)
    y_top, y_bot = float(np.percentile(G[:, 0], 50)), float(np.percentile(G[:, -1], 50))
    y_q = y_bot + 0.2 * (y_top - y_bot)
    cr = np.array([vs[min(np.argmax(col < y_q), len(vs) - 1)] for col in G])
    k, c0 = np.polyfit(us, cr, 1); k = float(np.clip(k, -0.3, 0.3)); c0 = float(np.median(cr - k * us))
    wall = lambda u: k * np.asarray(u) + c0
    w_end = lambda u: np.clip(np.minimum(np.asarray(u) - u_lo, u_hi - np.asarray(u)) / Q["taper"], 0, 1) ** 0.7
    top = lambda u: y_q + (y_top + 1.5 - y_q) * w_end(u)
    foot = y_bot - 0.5

    # the big shape: master columns and coarse lifts, with blocks broken out from above
    lifts = [foot - 4.0]
    while lifts[-1] < y_top + 6:
        lifts.append(lifts[-1] + rng.uniform(3.0, 7.0))
    cols = [u_lo]
    while cols[-1] < u_hi:
        cols.append(cols[-1] + rng.uniform(*Q["master"]))
    nl, nc = len(lifts) - 1, len(cols) - 1
    back = np.zeros((nl, nc))
    for _ in range(4):
        j0 = int(rng.integers(0, nc)); j1 = min(nc, j0 + int(rng.integers(1, 4)))
        back[:, j0:j1] += rng.uniform(*Q["buttress"])
    for i in range(Q["cuts"]):
        j0 = int(rng.integers(0, nc)); j1 = min(nc, j0 + int(rng.integers(1, 4)))
        big = rng.random() < 0.35
        kb = int(rng.integers(nl * (0.55 if big else 0.25), nl))
        back[kb:, j0:j1] += rng.uniform(*(Q["setback"] if big else Q["ledge"]))
    dens = field(rng)                                   # how broken the rock is, place to place

    ys = np.arange(lifts[0], y_top + 1.5 + 4.2 + s, s)
    U, Y = np.meshgrid(us, ys, indexing="ij")
    la, ca = np.array(lifts), np.array(cols)
    li = np.clip(np.searchsorted(la, Y, side="right") - 1, 0, nl - 1)
    ci = np.clip(np.searchsorted(ca, U, side="right") - 1, 0, nc - 1)
    D = -(Y - foot) * np.tan(np.radians(Q["batter_deg"])) - back[li, ci]

    # the weathering: beds (their own joints, group by group), grooves, weak beds, cracks, spalls, scoops, flutes
    r = srng
    sm = lambda x, a, b: np.clip((x - a) / (b - a), 0, 1) ** 2 * (3 - 2 * np.clip((x - a) / (b - a), 0, 1))
    if style == "blend":                                # each kind of weathering has its own strength, place to place
        fs = {k: field(r, n=4, lu=70.0, ly=22.0) for k in "BMEF"}
        W = {k: (lambda u, y, f=f: sm(f(u, y), 0.3, 0.72)) for k, f in fs.items()}
    else:
        W = {k: (lambda u, y: 1.0 + 0 * np.asarray(u, float) * np.asarray(y, float)) for k in "BMEF"}
    band = field(r, lu=40.0, ly=9.0); wob = field(r, lu=55.0, ly=14.0); wk = field(r, lu=45.0, ly=8.0)
    beds = [lifts[0]]
    while beds[-1] < ys[-1]:
        beds.append(beds[-1] + (r.uniform(*Q["thin"]) if r.random() < Q["thin_share"] else r.uniform(*Q["bed"])))
    group = []
    while len(group) < len(beds):
        group += [len(set(group))] * int(r.integers(1, 5))
    joints = {}
    for bi in range(len(beds) - 1):
        rows = (ys >= beds[bi]) & (ys < beds[bi + 1])
        if not rows.any():
            continue
        ym = (beds[bi] + beds[bi + 1]) / 2
        if group[bi] not in joints:
            js = [u_lo - r.uniform(0, 8)]
            while js[-1] < u_hi:
                js.append(js[-1] + r.uniform(*Q["joint"]) * (2.4 - 1.9 * float(dens(js[-1], ym))))
            joints[group[bi]] = np.array(js)
        js = joints[group[bi]]; n = len(js) - 1
        ji = np.clip(np.searchsorted(js, us, side="right") - 1, 0, n - 1)
        d_here = dens(us, ym)
        weak = r.random() < Q["weak_share"]
        ins = r.uniform(0, Q["inset"], n)
        weak_amt = r.uniform(*Q["weak"]) if weak else 0.0
        tu, ty = r.normal(0, Q["tilt"][0], n), r.normal(0.02, Q["tilt"][1], n)
        yy = ys[rows][None, :]; uu = us[:, None]
        sub = -ins[ji][:, None] + tu[ji][:, None] * (uu - ((js[ji] + js[ji + 1]) / 2)[:, None]) + ty[ji][:, None] * (yy - ym)
        sub -= (weak_amt * sm(wk(us, ym), 0.3, 0.6) * W["B"](us, ym))[:, None]          # a weak bed retreats in stretches, not end to end
        for yb in (beds[bi], beds[bi + 1]):                            # the groove wanders, deepens, thins and dies out
            rg = np.random.default_rng([seed, int(yb * 100) % 100000, 7])
            g = rg.uniform(*Q["bed_groove"]) * 2.2 * sm(band(us, yb), 0.38, 0.72) * (0.25 + 0.75 * W["B"](us, yb))
            line = yb + (wob(us, yb) - 0.5) * 2.4
            sub -= g[:, None] * np.clip(1 - np.abs(yy - line[:, None]) / (0.5 + 0.6 * band(us, yb + 3.0))[:, None], 0, 1)
        on = r.random(n + 1) < 0.25 + 0.7 * dens(js, ym)
        jg = np.where(on, r.uniform(*Q["joint_groove"], n + 1), 0.0)
        left = (us - js[ji]) < (js[ji + 1] - us)
        du = np.minimum(us - js[ji], js[ji + 1] - us)
        sub -= (np.where(left, jg[ji], jg[ji + 1]) * np.clip(1 - du / 0.8, 0, 1))[:, None]
        D[:, rows] += sub
    for _ in range(Q["cracks"]):                        # long cracks, jagged, running most of the height
        u0 = r.uniform(u_lo, u_hi); lean = r.normal(0, 0.25); ya = r.uniform(foot, foot + 10); yb = ya + r.uniform(10, 35)
        jag = np.interp(ys, np.arange(ys[0], ys[-1] + 4, 4.0), r.normal(0, 0.9, len(np.arange(ys[0], ys[-1] + 4, 4.0))))
        uc = u0 + lean * (ys - ya) + jag
        fade = np.clip(np.minimum(ys - ya, yb - ys) / 3.0, 0, 1)
        D -= r.uniform(0.5, 1.3) * fade[None, :] * np.clip(1 - np.abs(U - uc[None, :]) / 0.9, 0, 1)
    if Q["flutes"] > 0:
        fl = [u_lo]
        while fl[-1] < u_hi:
            fl.append(fl[-1] + r.uniform(*Q["flute_gap"]))
        fl = np.array(fl); fi = np.clip(np.searchsorted(fl, us, side="right") - 1, 0, len(fl) - 2)
        wdt = fl[fi + 1] - fl[fi]; ph = (us - fl[fi]) / wdt
        depth = r.uniform(0.3, 1.0, len(fl))[fi] * Q["flutes"]
        prof = np.clip(np.abs(ph - 0.5) * 2, 0, 1) ** 1.6          # a rib between two runnels
        f2 = field(r, lu=30.0, ly=20.0)
        D -= (depth * prof)[:, None] * 1.3 * sm(f2(U, Y), 0.3, 0.85) * W["F"](U, Y)
    for _ in range(Q["spalls"]):                        # a flat chip off whatever stands out there
        u0, yc = r.uniform(u_lo, u_hi), r.uniform(foot, y_top + 2); R = r.uniform(*Q["spall_r"])
        a = r.uniform(0, 6.28); gr = r.uniform(0.25, 0.8)
        near = (np.abs(us - u0) < R * 1.2)[:, None] & (np.abs(ys - yc) < R * 1.2)[None, :]
        if not near.any():
            continue
        lvl = float(np.percentile(D[near], 80)) - r.uniform(0.0, 0.8)
        plane = lvl + gr * (np.cos(a) * (U - u0) + np.sin(a) * (Y - yc))
        D -= np.clip(D - plane, 0, 1.8 * float(W["M"](u0, yc))) * np.clip(1.3 - ((U - u0) ** 2 + (Y - yc) ** 2) / (R * R), 0, 1)
    if Q["blur"] > 0:
        D = D + float(os.environ.get("ERODE", "0.4" if style == "blend" else "1.0")) * W["E"](U, Y) * (blur(D, Q["blur"] * 0.7 * 0.6 / s) - D)
    for _ in range(Q["scoops"]):                        # scoured hollows, wider than tall
        u0, yc = r.uniform(u_lo, u_hi), r.uniform(foot, y_top + 2); ru = r.uniform(1.5, 5.0); ry = ru * r.uniform(0.35, 0.8)
        q = ((U - u0) / ru) ** 2 + ((Y - yc) / ry) ** 2
        D -= r.uniform(0.3, 0.9) * float(W["E"](u0, yc)) * np.clip(1 - q, 0, 1)

    V = wall(U) + D
    Dv = D
    lap = np.zeros_like(Dv)
    lap[1:-1, 1:-1] = Dv[:-2, 1:-1] + Dv[2:, 1:-1] + Dv[1:-1, :-2] + Dv[1:-1, 2:] - 4 * Dv[1:-1, 1:-1]
    wear = np.clip(-lap / (s + 0.0), 0, 1) * rng.uniform(0.6, 1.0, D.shape); crev = np.clip(lap / (1.5 * s), 0, 1)
    # the cap: above its top the slab runs back level into the slope
    tp = top(us); it = np.clip(np.searchsorted(ys, tp) - 1, 0, len(ys) - 1)
    n_over = np.clip(np.arange(len(ys))[None, :] - it[:, None], 0, None)
    Vt = V[np.arange(len(us)), it][:, None]
    V = np.where(n_over > 0, Vt - n_over * s * 6.7, V)
    Y = np.where(n_over > 0, ys[it][:, None] + 0.25 * np.minimum(n_over, 1) + 0.07 * s * n_over, Y)
    wear = np.where(n_over == 1, 0.8, np.where(n_over > 1, 0.0, wear)); crev = np.where(n_over > 0, 0.0, crev)

    # the seabed may lie on the slab's ledges but never above them: H is the rock's height at each (u, v)
    H = np.full((len(us), len(vs)), foot)               # climbing from the foot: where the face first steps behind v
    alive = np.ones(H.shape, bool)
    for j in range(len(ys)):
        alive &= (n_over[:, j] == 0)[:, None] & (vs[None, :] <= V[:, j:j + 1])
        H = np.where(alive, ys[j], H)
    ku = int(round(3.0 / s))
    Hp = np.pad(H, ((ku, ku), (0, 5)), mode="edge")      # only broad ledges carry silt: 3 m clear each way, 2.5 m in from the lip
    H = np.min([Hp[ku + du:ku + du + H.shape[0], dv:dv + H.shape[1]] for du in range(-ku, ku + 1, max(1, ku // 5)) for dv in (0, 3, 5)], axis=0)
    Vtop = Vt[:, 0]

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
            p = np.stack([np.asarray(x, float) - org[0], np.asarray(z, float) - org[1]], -1)
            u, v = p @ udir, p @ vdir
            return np.where((u > u_lo - 5) & (u < u_hi + 5), carved(u, v) + dip * u, t.y(x, z))

    X = org[0] + U * udir[0] + V * vdir[0]; Z = org[1] + U * udir[1] + V * vdir[1]; Yw = Y + dip * U
    P3 = np.stack([X, Yw, Z], -1)
    under = Yw < Carved().y(X, Z) - 0.4
    nu, ny = D.shape
    verts, cols2 = [], []
    for a, b, c in (((0, 0), (1, 0), (1, 1)), ((0, 0), (1, 1), (0, 1))):
        idx = [(slice(o[0], nu - 1 + o[0]), slice(o[1], ny - 1 + o[1])) for o in (a, b, c)]
        keep = ~(under[idx[0]] & under[idx[1]] & under[idx[2]])
        verts.append(np.stack([P3[i][keep] for i in idx], 1).reshape(-1, 3))
        cols2.append(np.stack([np.stack([wear[i][keep], crev[i][keep]], -1) for i in idx], 1).reshape(-1, 2))
    v = np.vstack(verts); c2 = np.vstack(cols2)
    tris = np.arange(len(v)).reshape(-1, 3)
    n = np.cross(v[tris[:, 1]] - v[tris[:, 0]], v[tris[:, 2]] - v[tris[:, 0]])
    if (n @ np.array([vdir[0], 0, vdir[1]])).mean() < 0:
        tris = tris[:, ::-1]
    return v, tris, c2, Carved(), dict(udir=udir, vdir=vdir)


if __name__ == "__main__":
    t = C.Terrain(sys.argv[1])
    rect = tuple(float(a) for a in sys.argv[2:6])
    out = Path(sys.argv[6]); out.mkdir(parents=True, exist_ok=True)
    seed = int(sys.argv[7]) if len(sys.argv) > 7 else 0; style = sys.argv[8] if len(sys.argv) > 8 else "bedded"
    v, tris, c2, carved, info = build(t, rect, seed, style)
    c = np.array([(rect[0] + rect[2]) / 2, 0.0, (rect[1] + rect[3]) / 2])
    m = rockgen.Mesh(v - c, tris, ["floor_rock"] * len(tris))
    m.colors = np.concatenate([c2, np.full((len(v), 1), 0.37), np.full((len(v), 1), 0.3)], 1).astype(np.float32)
    rockgen.write_glb(rockgen.Rock("cliff", m, None, 0, 0), out / "cliff.glb")
    tv, tt = C.terrain_mesh(carved, rect, step=1.0)
    rockgen.write_glb(rockgen.Rock("seabed", rockgen.Mesh(tv - c, tt, ["floor_silt"] * len(tt)), None, 0, 0), out / "seabed.glb")
    (out / "view.txt").write_text(repr({"u": [float(x) for x in info["udir"]], "v": [float(x) for x in info["vdir"]], "ymid": float((v[:, 1].min() + v[:, 1].max()) / 2)}))
    print(f"{style}: {len(tris)} triangles; y {v[:,1].min():.0f}..{v[:,1].max():.0f}")
