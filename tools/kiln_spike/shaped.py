"""Shaped parts (pauldron shell, glove, nozzle): their dimensions, a fast voxel model of each, and a direct fit of each
to its Tripo part. python shaped.py fit <out.json> [passes]   (cadkit venv)"""
import json, math, sys, time
import numpy as np
import meshio as M, suit_vox as SV

D2R = math.pi / 180
# name: (start, span)
SPEC = {
    "pauldron": {"pd_cx": (-0.0185, 0.05), "pd_cy": (1.452, 0.05), "pd_cz": (0.2405, 0.05), "pd_rx": (0.158, 0.04), "pd_ry": (0.231, 0.05), "pd_rz": (0.192, 0.05),
                 "pd_tilt": (0.0, 20.0), "pd_ix": (-0.0185, 0.05), "pd_iy": (1.40, 0.07), "pd_iz": (0.19, 0.07),
                 "pd_irx": (0.2, 0.06), "pd_iry": (0.25, 0.08), "pd_irz": (0.13, 0.05), "pd_itilt": (35.0, 30.0),
                 "pd_cut": (0.0, 0.05), "pd_cuttilt": (0.0, 20.0)},
    "hand": {"hd_wx": (0.045, 0.04), "hd_wy": (0.935, 0.04), "hd_wz": (0.52, 0.04), "hd_crx": (0.06, 0.025), "hd_crz": (0.05, 0.025), "hd_cuff_len": (0.05, 0.03),
             "hd_kx": (0.056, 0.04), "hd_ky": (0.79, 0.04), "hd_kz": (0.517, 0.04), "hd_space": (0.03, 0.012), "hd_kr": (0.028, 0.012), "hd_fr": (0.02, 0.006),
             "hd_len1": (0.045, 0.012), "hd_len2": (0.04, 0.01), "hd_curl1": (30.0, 25.0), "hd_curl2": (50.0, 20.0), "hd_lean": (30.0, 30.0),
             "hd_tx": (0.09, 0.04), "hd_ty": (0.88, 0.05), "hd_tz": (0.48, 0.04), "hd_ta": (32.0, 40.0), "hd_tb": (11.0, 40.0),
             "hd_tlen": (0.05, 0.02), "hd_tr": (0.028, 0.008)},
    "nozzle": {"nz_x": (-0.32, 0.06), "nz_y": (1.19, 0.06), "nz_z": (0.11, 0.04), "nz_lean": (24.0, 30.0), "nz_splay": (5.0, 20.0),
               "nz_neck_r": (0.06, 0.03), "nz_neck_len": (0.08, 0.05), "nz_r0": (0.05, 0.03), "nz_r1": (0.068, 0.03), "nz_len": (0.1, 0.05), "nz_wall": (0.012, 0.005), "nz_bore": (0.15, 0.07)},
}
TARGET = {"pauldron": ["tripo_part_10"], "hand": ["tripo_part_9"], "nozzle": ["tripo_part_12", "tripo_part_15"]}
KILN = {"pauldron": r"^Pauldron(Cap)?R$", "hand": r"^((WristSeal|Palm|Finger|Thumb)R\d?|Hand\w*R)$", "nozzle": r"^Nozzle\w*R$"}
START = {k: v[0] for g in SPEC.values() for k, v in g.items()}


def capsule(a, b, r):
    return [("cyl", tuple(a), tuple(b), r, r, 1.0), ("sph", tuple(a), r), ("sph", tuple(b), r)]


def items(P, part):
    if part == "pauldron":
        return [("pauldron", P)]
    if part == "nozzle":
        l, s = P["nz_lean"] * D2R, P["nz_splay"] * D2R
        d = np.array([-math.sin(l) * math.cos(s), -math.cos(l) * math.cos(s), math.sin(s)])
        J = np.array([P["nz_x"], P["nz_y"], P["nz_z"]])
        return [("cyl", tuple(J - d * P["nz_neck_len"]), tuple(J), P["nz_neck_r"], P["nz_neck_r"], 1.0),
                ("cup", tuple(J), tuple(J + d * P["nz_len"]), P["nz_r0"], P["nz_r1"], P["nz_wall"], P["nz_bore"])]
    w = np.array([P["hd_wx"], P["hd_wy"], P["hd_wz"]])
    L = P["hd_lean"] * D2R
    dirf = lambda c: np.array([math.sin(L), -math.cos(c) * math.cos(L), -math.sin(c) * math.cos(L)])
    c1, c2 = P["hd_curl1"] * D2R, (P["hd_curl1"] + P["hd_curl2"]) * D2R
    ang = np.linspace(0, 2 * math.pi, 16, endpoint=False)
    rim = np.stack([w[0] + P["hd_crx"] * np.cos(ang), np.full(16, w[1]), w[2] + P["hd_crz"] * np.sin(ang)], 1)
    hull_pts = [rim, rim - [0, P["hd_cuff_len"], 0]]
    out = []
    for f in range(4):
        base = np.array([P["hd_kx"] + (f - 1.5) * P["hd_space"], P["hd_ky"], P["hd_kz"]])
        hull_pts.append(base + P["hd_kr"] * BALL)
        p1 = base + P["hd_len1"] * dirf(c1); p2 = p1 + P["hd_len2"] * dirf(c2)
        out += capsule(base, p1, P["hd_fr"]) + capsule(p1, p2, P["hd_fr"] * 0.92)
    a = P["hd_ta"] * D2R
    dirt = lambda b: np.array([math.sin(a) * math.cos(b), -math.cos(a) * math.cos(b), -math.sin(b)])
    tb = np.array([P["hd_tx"], P["hd_ty"], P["hd_tz"]])
    hull_pts.append(tb + P["hd_tr"] * BALL)
    p1 = tb + P["hd_tlen"] * dirt(P["hd_tb"] * D2R); p2 = p1 + 0.6 * P["hd_tlen"] * dirt((P["hd_tb"] + 30) * D2R)
    return [("hull", np.concatenate(hull_pts))] + out + capsule(tb, p1, P["hd_tr"]) + capsule(p1, p2, P["hd_tr"] * 0.9)


_t = np.linspace(0, math.pi, 7)[1:-1]
BALL = np.array([[0, 1, 0], [0, -1, 0]] + [[math.sin(t) * math.cos(p), math.cos(t), math.sin(t) * math.sin(p)] for t in _t for p in np.linspace(0, 2 * math.pi, 10, endpoint=False)])


def _in_ell(X, Y, Z, c, r, tilt):
    """Inside an ellipsoid whose own axes are leaned by tilt degrees about the forward (x) axis."""
    ct, st = math.cos(tilt * D2R), math.sin(tilt * D2R)
    qx, qy, qz = X - c[0], Y - c[1], Z - c[2]
    ly, lz = qy * ct + qz * st, -qy * st + qz * ct
    return (qx / max(r[0], 0.01)) ** 2 + (ly / max(r[1], 0.01)) ** 2 + (lz / max(r[2], 0.01)) ** 2 <= 1


def pauldron_occ(P, X, Y, Z):
    """Outer ellipsoid, hollowed by a second ellipsoid, trimmed below a plane."""
    c = (P["pd_cx"], P["pd_cy"], P["pd_cz"])
    a = P["pd_cuttilt"] * D2R
    above = (Y - c[1]) * math.cos(a) + (Z - c[2]) * math.sin(a) >= -P["pd_cut"]
    return _in_ell(X, Y, Z, c, (P["pd_rx"], P["pd_ry"], P["pd_rz"]), P["pd_tilt"]) & above & \
        ~_in_ell(X, Y, Z, (P["pd_ix"], P["pd_iy"], P["pd_iz"]), (P["pd_irx"], P["pd_iry"], P["pd_irz"]), P["pd_itilt"])


def occupancy(its, sl):
    X, Y, Z = np.meshgrid(SV.AX[0][sl[0]], SV.AX[1][sl[1]], SV.AX[2][sl[2]], indexing="ij", sparse=True)
    occ = np.zeros((sl[0].stop - sl[0].start, sl[1].stop - sl[1].start, sl[2].stop - sl[2].start), bool)
    for it in its:
        k = it[0]
        if k == "pauldron":
            occ |= pauldron_occ(it[1], X, Y, Z)
        elif k == "hull":
            from scipy.spatial import Delaunay
            G = np.stack(np.broadcast_arrays(X, Y, Z), -1).reshape(-1, 3)
            occ |= (Delaunay(it[1]).find_simplex(G) >= 0).reshape(occ.shape)
        elif k == "cup":
            a, b, r0, r1, wall, bore = np.array(it[1], float), np.array(it[2], float), it[3], it[4], it[5], it[6]
            d = b - a; Ln = np.linalg.norm(d); d = d / Ln
            px, py, pz = X - a[0], Y - a[1], Z - a[2]
            t = px * d[0] + py * d[1] + pz * d[2]
            rad = np.sqrt((px - t * d[0]) ** 2 + (py - t * d[1]) ** 2 + (pz - t * d[2]) ** 2)
            ro = r0 + (r1 - r0) * t / Ln
            occ |= (t >= 0) & (t <= Ln) & (rad <= ro) & ~((t >= bore * Ln) & (rad <= ro - wall))
        elif k == "ell":
            c, r = it[1], it[2]
            occ |= ((X - c[0]) / r[0]) ** 2 + ((Y - c[1]) / r[1]) ** 2 + ((Z - c[2]) / r[2]) ** 2 <= 1
        elif k == "sph":
            c, r = it[1], it[2]
            occ |= (X - c[0]) ** 2 + (Y - c[1]) ** 2 + (Z - c[2]) ** 2 <= r * r
        elif k == "cyl":
            a, b, r0, r1 = np.array(it[1], float), np.array(it[2], float), it[3], it[4]
            d = b - a; Ln = np.linalg.norm(d); d = d / Ln
            px, py, pz = X - a[0], Y - a[1], Z - a[2]
            t = px * d[0] + py * d[1] + pz * d[2]
            rad2 = (px - t * d[0]) ** 2 + (py - t * d[1]) ** 2 + (pz - t * d[2]) ** 2
            occ |= (t >= 0) & (t <= Ln) & (rad2 <= (r0 + (r1 - r0) * t / Ln) ** 2)
    return occ


def target(part, pad=10):
    d = np.load("out/tripo_vox.npz")
    T = np.any([d[p] for p in TARGET[part]], 0)
    idx = np.argwhere(T)
    sl = tuple(slice(max(0, idx[:, i].min() - pad), min(M.SHAPE[i], idx[:, i].max() + pad + 1)) for i in range(3))
    return T[sl], sl


def surface_gap_mm(a, b):
    """Mean distance between two solids' surfaces, both ways, in mm."""
    from scipy import ndimage as ndi
    sa, sb = a & ~ndi.binary_erosion(a), b & ~ndi.binary_erosion(b)
    if not sa.any() or not sb.any():
        return float("nan")
    return float((ndi.distance_transform_edt(~sb)[sa].mean() + ndi.distance_transform_edt(~sa)[sb].mean()) / 2 * M.H * 1000)


def fit(part, passes, P):
    from scipy.optimize import minimize
    names = list(SPEC[part]); x0 = np.array([P[k] for k in names]); span = np.array([SPEC[part][k][1] for k in names])
    T, sl = target(part)
    def iou(x):
        Q = dict(P); Q.update(zip(names, x))
        o = occupancy(items(Q, part), sl)
        return (o & T).sum() / max(1, (o | T).sum())
    best = [1 - iou(x0), x0.copy()]
    def f(x):
        v = 1 - iou(x)
        if v < best[0]:
            best[:] = [v, np.array(x)]
        return v
    s0 = iou(x0); t0 = time.time()
    for i in range(passes):
        prev = best[0]
        minimize(f, best[1], method="Powell", bounds=list(zip(x0 - 2 * span, x0 + 2 * span)), options={"maxiter": 1, "xtol": 1e-3, "ftol": 1e-5})
        if prev - best[0] < 2e-4:
            break
    print(f"{part}: fast-model overlap {s0:.3f} -> {iou(best[1]):.3f} ({i + 1} passes, {time.time() - t0:.0f}s)", flush=True)
    return {k: round(float(v), 4) for k, v in zip(names, best[1])}


if __name__ == "__main__":
    if sys.argv[1] == "fit":
        P = dict(START)
        if len(sys.argv) > 4:
            P.update(json.load(open(sys.argv[4]))["params"])
        for part in (sys.argv[5:] or SPEC):
            P.update(fit(part, int(sys.argv[3]) if len(sys.argv) > 3 else 15, P))
        json.dump({"params": P}, open(sys.argv[2], "w"), indent=1)
    if sys.argv[1] == "score":                                    # true score of a baked model: shaped.py score <kiln_parts.npz>
        import re
        parts = M.load(sys.argv[2]); res = {}
        for part in SPEC:
            T, sl = target(part)
            occ = np.zeros(M.SHAPE, bool); n = 0
            for name, (v, t) in parts.items():
                if re.match(KILN[part], name.replace("Mesh_", "")):
                    v2, t2, _ = M.cap_holes(v, t); occ |= M.voxelise(v2, t2)[0]; n += 1
            K = occ[sl]
            res[part] = {"overlap": float((K & T).sum() / max(1, (K | T).sum())), "gap_mm": surface_gap_mm(K, T), "kiln_L": float(occ.sum() * 1e-3), "tripo_L": float(T.sum() * 1e-3)}
            print(f"{part:9s} {n:2d} meshes  overlap {res[part]['overlap']:.3f}  surface gap {res[part]['gap_mm']:.1f} mm  kiln {res[part]['kiln_L']:.2f} L  tripo {res[part]['tripo_L']:.2f} L")
        json.dump(res, open(sys.argv[2].replace(".npz", "_shape.json"), "w"), indent=1)
