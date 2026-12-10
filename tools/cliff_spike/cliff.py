"""Cliff formation prototype (#2302): beds and joints over a steep band of the generated terrain, each cell a bevelled
block from rockgen's facet code, standing proud of the smooth seabed on its own flat facades.

    python cliff.py <terrain.json> <x0> <z0> <x1> <z1> <out dir> [seed]

Frame of the formation: u along the cliff (strike), v out of the cliff (downslope, horizontal), y up.
"""
import json, sys
from pathlib import Path
import numpy as np
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "rockgen"))
import facet, rockgen

P = dict(
    bed=(2.5, 8.0),          # bed thickness range, m
    joint=(4.0, 16.0),       # joint spacing along the cliff, m
    dip_deg=4.0,             # the beds' tilt along the cliff (max)
    proud=(1.0, 3.5),        # how far a facade stands out of the seabed, m
    embed=3.0,               # how far a block reaches back into the seabed, m
    facade=(25.0, 55.0),     # length of one straight facade panel, m
    setback=(-0.7, 0.5),     # each bed's own step out (+) or in (-) from its tier's facade, m
    tier=(3, 6),             # beds per tier (high exclusive): a tier is one near-vertical face, then a ledge
    overhang=(0.0, 1.2),     # how far a tier's top bed juts out, m
    jitter=0.5,              # each block's own push in or out, m
    steep_deg=24.0,          # terrain steeper than this is cliff
    skip=0.04,               # share of cells left empty (a notch)
    pillar=0.3,             # share of cells joined with the one above (a tall block)
    bevel=0.14,              # bevel width, m
    wear_band=0.022,         # worn rim, as a fraction of block size
)


class Terrain:
    def __init__(self, path):
        d = json.load(open(path))
        self.nx, self.nz, self.c = d["nx"], d["nz"], d["cell_m"]
        self.h = np.array(d["height"], float).reshape(self.nz, self.nx)

    def y(self, x, z):
        fx = np.clip((np.asarray(x, float) + self.nx * self.c / 2) / self.c, 0, self.nx - 1.001)
        fz = np.clip((np.asarray(z, float) + self.nz * self.c / 2) / self.c, 0, self.nz - 1.001)
        i, j = fx.astype(int), fz.astype(int)
        tx, tz = fx - i, fz - j
        h = self.h
        return (h[j, i] * (1 - tx) + h[j, i + 1] * tx) * (1 - tz) + (h[j + 1, i] * (1 - tx) + h[j + 1, i + 1] * tx) * tz


def build(t, rect, seed=0):
    rng = np.random.default_rng(seed)
    x0, z0, x1, z1 = rect
    # the frame: v is the mean downslope direction over the steep cells of the patch
    xs, zs = np.meshgrid(np.arange(x0, x1, 2.0), np.arange(z0, z1, 2.0))
    e = 1.0
    gx = (t.y(xs + e, zs) - t.y(xs - e, zs)) / (2 * e)
    gz = (t.y(xs, zs + e) - t.y(xs, zs - e)) / (2 * e)
    steep = np.degrees(np.arctan(np.hypot(gx, gz))) > P["steep_deg"]
    vdir = -np.array([gx[steep].mean(), gz[steep].mean()]); vdir /= np.linalg.norm(vdir)
    udir = np.array([-vdir[1], vdir[0]])
    org = np.array([(x0 + x1) / 2, (z0 + z1) / 2])
    pu = (np.stack([xs[steep], zs[steep]], 1) - org) @ udir
    pv = (np.stack([xs[steep], zs[steep]], 1) - org) @ vdir
    u_lo, u_hi = np.percentile(pu, 2), np.percentile(pu, 98)
    v_lo, v_hi = pv.min() - 12, pv.max() + 12
    dip = np.tan(np.radians(rng.uniform(-P["dip_deg"], P["dip_deg"])))

    def world(u, v):
        p = org + np.multiply.outer(u, udir) + np.multiply.outer(v, vdir)
        return p[..., 0], p[..., 1]

    def ground(u, v):                                 # terrain height in the bedding's own (sheared) coordinates
        return t.y(*world(u, v)) - dip * np.asarray(u)

    vs = np.arange(v_lo, v_hi, 0.5)
    us = np.arange(u_lo, u_hi, 1.0)
    G = ground(us[:, None], vs[None, :])              # (U, V)
    y_top, y_bot = np.percentile(G[:, 0], 50), np.percentile(G[:, -1], 50)
    slope_uv = np.degrees(np.arctan(np.abs(np.gradient(G, 0.5, axis=1))))

    # beds from just under the foot to just over the rim
    beds = [y_bot - 2.0]
    while beds[-1] < y_top + 1.0:
        beds.append(beds[-1] + rng.uniform(*P["bed"]))
    # facade panels: straight runs along u
    panels = [u_lo]
    while panels[-1] < u_hi:
        panels.append(panels[-1] + rng.uniform(*P["facade"]))
    panels[-1] = u_hi

    def face_v(u, y):                                 # where the seabed crosses height y, walking out from the cliff
        col = G[np.clip(np.searchsorted(us, u), 0, len(us) - 1)]
        below = np.nonzero(col < y)[0]
        if len(below) == 0 or below[0] == 0:
            return None
        k = below[0]
        return float(vs[k]), float(slope_uv[np.clip(np.searchsorted(us, u), 0, len(us) - 1), max(k - 3, 0):k + 3].max())

    blocks, taken = [], set()
    # tiers: runs of beds that share one near-vertical facade, each tier stepping back to a ledge
    tier_of, tier_base, ti = [], [], 0
    while len(tier_of) < len(beds) - 1:
        n = int(rng.integers(*P["tier"]))
        tier_base += [len(tier_of)] * n
        tier_of += [ti] * n
        ti += 1
    tier_of, tier_base = tier_of[:len(beds) - 1], tier_base[:len(beds) - 1]
    facade = {}
    for bi in range(len(beds) - 1):
        yb, yt = beds[bi], beds[bi + 1]
        last_in_tier = bi + 1 >= len(beds) - 1 or tier_of[bi + 1] != tier_of[bi]
        for pi in range(len(panels) - 1):
            a, b = panels[pi], panels[pi + 1]
            key = (tier_of[bi], pi)
            if key not in facade:                     # the tier's facade: a straight line proud of the seabed at its base
                y_base = beds[tier_base[bi]] + 0.5
                t_end = max(i for i in range(len(tier_of)) if tier_of[i] == tier_of[bi]) + 1
                samp = []
                for u in np.linspace(a + 1, b - 1, 7):   # the tier is cliff where the seabed is steep anywhere up its height
                    f0 = face_v(u, y_base)
                    steepest = max([f[1] for f in (face_v(u, yy) for yy in np.linspace(y_base, beds[t_end] - 0.5, 4)) if f is not None] or [0.0])
                    if f0 is not None and steepest > P["steep_deg"]:
                        samp.append((u, f0))
                if len(samp) < 3:
                    facade[key] = None
                else:
                    su = np.array([q[0] for q in samp]); sv = np.array([q[1][0] for q in samp])
                    k = float(np.clip(np.polyfit(su, sv, 1)[0], -0.35, 0.35))
                    facade[key] = (k, float(np.median(sv - k * su)) + rng.uniform(*P["proud"]))
            if facade[key] is None:
                continue
            k, c0 = facade[key]
            step = rng.uniform(*P["setback"]) + (rng.uniform(*P["overhang"]) if last_in_tier else 0.0)
            # joints, staggered bed to bed
            js = [a]
            while js[-1] < b - P["joint"][0] * 0.6:
                js.append(min(b, js[-1] + rng.uniform(*P["joint"])))
            if b - js[-1] > 0.5:
                js.append(b)
            for ji in range(len(js) - 1):
                if (bi, pi, ji) in taken or rng.random() < P["skip"]:
                    continue
                ua, ub = js[ji], js[ji + 1]
                top = yt
                if not last_in_tier and rng.random() < P["pillar"]:
                    top = beds[bi + 2]; taken.add((bi + 1, pi, ji))
                um = (ua + ub) / 2
                fv = face_v(um, (yb + top) / 2)
                if fv is None:
                    continue
                front = k * um + c0 + step + rng.normal() * P["jitter"]
                bottom = yb
                if bi == tier_base[bi]:                # a tier's lowest bed is rooted: it goes down into the seabed in front
                    bottom = min(yb, float(ground(um, front)) - 1.5)
                back = min(fv[0], front - 1.0) - P["embed"]
                if front - back < 1.5:
                    continue
                half = np.array([(ub - ua) / 2 * 1.07, (top - bottom) / 2 * 1.06, (front - back) / 2])
                f = facet.box(half)                    # local x = u, y = y, z = v
                cuts = []
                for _ in range(int(rng.integers(0, 3))):   # chips off the exposed corners
                    n = np.array([rng.choice([-1, 1]) * rng.uniform(0.5, 1.0), rng.choice([-1, 1]) * rng.uniform(0.2, 0.9), rng.uniform(0.6, 1.0)])
                    n /= np.linalg.norm(n)
                    cuts.append((n, float(np.sqrt(((half * n) ** 2).sum())) * rng.uniform(0.9, 0.98)))
                n = np.array([rng.normal() * 0.07, rng.normal() * 0.1 + 0.04, 1.0]); n /= np.linalg.norm(n)   # the face leans a little
                cuts.append((n, float(np.sqrt(((half * n) ** 2).sum())) * rng.uniform(0.9, 0.98)))
                for sgn in (-1, 1):                    # joint faces lean a little
                    n = np.array([sgn, rng.normal() * 0.06, rng.normal() * 0.1]); n /= np.linalg.norm(n)
                    cuts.append((n, float(np.sqrt(((half * n) ** 2).sum())) * rng.uniform(0.95, 1.0)))
                for n, hh in cuts:
                    f = facet.clip(f, n, hh)
                g = facet.bevel(f, rng, P["bevel"])
                if not facet.is_closed(facet.weld(g)[1]):
                    g = f
                # into the world: turn the panel's facade angle, move, then shear by the bedding dip
                ang = np.arctan(k)
                rot = np.array([[np.cos(ang), 0, -np.sin(ang)], [0, 1, 0], [np.sin(ang), 0, np.cos(ang)]])
                centre = np.array([um, (bottom + top) / 2, (front + back) / 2])
                out = []
                for face in g:
                    q = face["pts"] @ rot.T + centre
                    q[:, 1] += dip * q[:, 0]
                    w = np.stack([org[0] + q[:, 0] * udir[0] + q[:, 2] * vdir[0], q[:, 1], org[1] + q[:, 0] * udir[1] + q[:, 2] * vdir[1]], 1)
                    n = np.cross(w[1] - w[0], w[2] - w[0])
                    for i in range(2, len(w) - 1):
                        if np.linalg.norm(n) > 1e-9:
                            break
                        n = np.cross(w[i] - w[0], w[i + 1] - w[0])
                    out.append({"pts": w, "n": n / (np.linalg.norm(n) + 1e-12), "bevel": face["bevel"]})
                blocks.append(out)
    return blocks, dict(udir=udir, vdir=vdir, org=org, beds=len(beds) - 1, panels=len(panels) - 1)


def mesh(blocks, t, rng):
    """Blocks to one mesh, as facet.mesh_blocks, but with crevices from near neighbours only and buried faces dropped."""
    verts, tris, wear, owner, groups, face_of = [], [], [], [], [], []
    cent = np.array([np.vstack([f["pts"] for f in b]).mean(0) for b in blocks])
    rad = np.array([np.ptp(np.vstack([f["pts"] for f in b]), axis=0).max() for b in blocks])
    for bi, b in enumerate(blocks):
        pts, loops = facet.weld(b)
        base = len(verts); size = float(np.ptp(pts, axis=0).mean())
        verts.extend(pts); wear.extend([1.0] * len(pts))
        for f, loop in zip(b, loops):
            if len(loop) < 3:
                continue
            q = pts[loop]
            if (q[:, 1] < t.y(q[:, 0], q[:, 2]) - 0.3).all():          # the whole face is under the seabed
                continue
            if f["bevel"]:
                for i in range(1, len(loop) - 1):
                    tris.append((base + loop[0], base + loop[i], base + loop[i + 1]))
                continue
            c = q.mean(0)
            k = min(0.45, P["wear_band"] * size / max(float(np.linalg.norm(q - c, axis=1).mean()), 1e-6))
            inner = len(verts)
            verts.extend(c + (q - c) * (1 - k)); verts.append(c); wear.extend([0.0] * (len(loop) + 1))
            centre = inner + len(loop)
            groups.append(([base + i for i in loop], list(range(inner, centre + 1))))
            for i in range(len(loop)):
                j = (i + 1) % len(loop)
                tris += [(base + loop[i], base + loop[j], inner + j), (base + loop[i], inner + j, inner + i), (inner + i, inner + j, centre)]
        owner.extend([bi] * (len(verts) - base))
    v = np.array(verts); own = np.array(owner); crev = np.zeros(len(v))
    for bi, b in enumerate(blocks):
        near = np.nonzero((np.linalg.norm(cent - cent[bi], axis=1) < rad + rad[bi]) & (np.arange(len(blocks)) != bi))[0]
        sel = np.isin(own, near)
        if not sel.any():
            continue
        depth = np.full(int(sel.sum()), np.inf)
        for f in b:
            depth = np.minimum(depth, float(f["pts"][0] @ f["n"]) - v[sel] @ f["n"])
        crev[sel] = np.maximum(crev[sel], np.maximum(depth, 0.0))
    crev = np.clip(crev / 0.35, 0, 1)
    for rim, mid in groups:
        crev[mid] = crev[rim].min()
    w = np.array(wear) * (1 - crev) * rng.uniform(0.55, 1.0, len(v))
    tr = np.array(tris, dtype=np.int64)
    used = np.unique(tr); remap = np.full(len(v), -1); remap[used] = np.arange(len(used))
    return v[used], remap[tr], w[used], crev[used]


def terrain_mesh(t, rect, step=2.0, pad=40.0):
    x0, z0, x1, z1 = rect
    xs = np.arange(x0 - pad, x1 + pad + step, step); zs = np.arange(z0 - pad, z1 + pad + step, step)
    X, Z = np.meshgrid(xs, zs)
    v = np.stack([X.ravel(), t.y(X, Z).ravel(), Z.ravel()], 1)
    nxs, nzs = len(xs), len(zs)
    i = (np.arange(nzs - 1)[:, None] * nxs + np.arange(nxs - 1)[None, :]).ravel()
    tris = np.concatenate([np.stack([i, i + nxs, i + 1], 1), np.stack([i + 1, i + nxs, i + nxs + 1], 1)])
    return v, tris


if __name__ == "__main__":
    t = Terrain(sys.argv[1])
    rect = tuple(float(a) for a in sys.argv[2:6])
    out = Path(sys.argv[6]); seed = int(sys.argv[7]) if len(sys.argv) > 7 else 0
    blocks, info = build(t, rect, seed)
    v, tris, wear, crev = mesh(blocks, t, np.random.default_rng(seed + 1))
    c = np.array([(rect[0] + rect[2]) / 2, 0.0, (rect[1] + rect[3]) / 2])
    m = rockgen.Mesh(v - c, tris, ["floor_rock"] * len(tris))
    m.colors = np.stack([wear, crev, np.full(len(v), 0.37), np.full(len(v), 0.3)], 1).astype(np.float32)
    rockgen.write_glb(rockgen.Rock("cliff", m, None, 0, 0), out / "cliff.glb")
    tv, tt = terrain_mesh(t, rect)
    tm = rockgen.Mesh(tv - c, tt, ["floor_silt"] * len(tt))
    rockgen.write_glb(rockgen.Rock("seabed", tm, None, 0, 0), out / "seabed.glb")
    (out / "view.txt").write_text(repr({"u": [float(x) for x in info["udir"]], "v": [float(x) for x in info["vdir"]], "ymid": float((v[:, 1].min() + v[:, 1].max()) / 2)}))
    print(f"{len(blocks)} blocks, {len(tris)} triangles, {info['beds']} beds, {info['panels']} panels; y {v[:,1].min():.0f}..{v[:,1].max():.0f}")
