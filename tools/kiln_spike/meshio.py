"""Shared helpers: load dumped parts, put the Tripo suit in the kiln frame, voxelise closed meshes."""
import numpy as np

H = 0.01                                             # voxel size, m
ORIGIN = np.array([-0.62, -0.03, -0.72]) + 0.0037    # grid corner (kiln frame), nudged off round numbers
SHAPE = (124, 222, 144)                              # x fwd, y up, z right


def load(path):
    d = np.load(path)
    return {k[:-2]: (d[k], d[k[:-2] + "|t"]) for k in d.files if k.endswith("|v")}


def tripo_to_kiln(v, scale=1.0, dx=0.0):
    """Tripo: x sideways, y up, z forward. Kiln: x forward, y up, z right."""
    return np.stack([v[:, 2] * scale + dx, v[:, 1] * scale, v[:, 0] * scale], 1)


def _parity(v, t, axis):
    o = [a for a in range(3) if a != axis]
    g = (v - ORIGIN) / H                              # grid coordinates
    n = [SHAPE[o[0]], SHAPE[o[1]]]
    cnt = np.zeros((SHAPE[axis] + 1, n[0], n[1]), np.int32)
    P = g[t]                                          # (T, 3, 3)
    for tri in P:
        a, b, c = tri[:, o]
        lo = np.maximum(np.floor(tri[:, o].min(0) - 0.5).astype(int), 0)
        hi = np.minimum(np.ceil(tri[:, o].max(0) - 0.5).astype(int) + 1, n)
        if hi[0] <= lo[0] or hi[1] <= lo[1]:
            continue
        U, V = np.meshgrid(np.arange(lo[0], hi[0]) + 0.5, np.arange(lo[1], hi[1]) + 0.5, indexing="ij")
        d = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(d) < 1e-12:
            continue
        w0 = ((b[1] - c[1]) * (U - c[0]) + (c[0] - b[0]) * (V - c[1])) / d
        w1 = ((c[1] - a[1]) * (U - c[0]) + (a[0] - c[0]) * (V - c[1])) / d
        w2 = 1 - w0 - w1
        m = (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
        if not m.any():
            continue
        depth = w0[m] * tri[0, axis] + w1[m] * tri[1, axis] + w2[m] * tri[2, axis]
        k = np.clip(np.ceil(depth - 0.5).astype(int), 0, SHAPE[axis])
        np.add.at(cnt, (k, (U[m] - 0.5).astype(int), (V[m] - 0.5).astype(int)), 1)
    occ = (np.cumsum(cnt, 0)[:-1] % 2).astype(bool)   # (axis, o0, o1)
    return np.moveaxis(occ, 0, axis) if axis != 2 else np.transpose(occ, (1, 2, 0))


def voxelise(v, t):
    """Filled voxels by majority of three ray directions; also the share of voxels where the directions disagree."""
    a = [_parity(v, t, ax) for ax in range(3)]
    s = a[0].astype(np.int8) + a[1] + a[2]
    occ = s >= 2
    return occ, float(((s == 1) | (s == 2)).sum() / max(1, occ.sum()))


def weld(v, t, tol=1e-5):
    key = np.round(v / tol).astype(np.int64)
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    t2 = inv.reshape(-1)[t]
    t2 = t2[(t2[:, 0] != t2[:, 1]) & (t2[:, 1] != t2[:, 2]) & (t2[:, 0] != t2[:, 2])]
    return v[first], t2


def cap_holes(v, t):
    """Close every open boundary loop with a fan from its centroid. Returns (v, t, [loop sizes])."""
    v, t = weld(v, t)
    e = np.concatenate([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]])
    und = np.sort(e, 1)
    uniq, cnt = np.unique(und, axis=0, return_counts=True)
    single = {tuple(x) for x in uniq[cnt == 1]}
    nxt = {}
    for a, b in e:
        if (min(a, b), max(a, b)) in single:
            nxt.setdefault(int(a), []).append(int(b))
    V, T, loops, used = [v], [t], [], set()
    n = len(v)
    for start in list(nxt):
        if start in used:
            continue
        loop, cur = [], start
        while cur not in used and cur in nxt:
            used.add(cur); loop.append(cur)
            cand = [b for b in nxt[cur] if b not in used] or nxt[cur][:1]
            cur = cand[0]
        if len(loop) < 3:
            continue
        loops.append(len(loop))
        V.append(v[loop].mean(0)[None])
        T.append(np.array([[loop[(i + 1) % len(loop)], loop[i], n] for i in range(len(loop))]))
        n += 1
    return np.concatenate(V), np.concatenate(T), loops
