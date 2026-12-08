"""Fit every dimension to both references at once: Tripo part volumes (depth) and the art's three outlines (width, height).
python fit_combined.py <in.json> <out.json> <passes> [volume weight, default 0.5]"""
import json, sys, time
import numpy as np
from PIL import Image
from scipy.optimize import minimize
import suit_vox as SV, suit_params as SP

src, dst, passes = sys.argv[1], sys.argv[2], int(sys.argv[3])
wv = float(sys.argv[4]) if len(sys.argv) > 4 else 0.5
P0 = json.load(open(src))["params"]
VIEWS = ("front", "side", "back")
ART = {v: np.array(Image.open(f"out/art_mask_{v}.png")) > 127 for v in VIEWS}
lab, near = SV.territories()
names = list(SP.SPEC) + ["dx_front", "dx_side", "dx_back"]
x0 = np.array([P0.get(k, 0.0) for k in names])
span = np.array([2.0 * SP.SPEC[k][1] for k in SP.SPEC] + [25.0, 40.0, 25.0])
lo = np.array([SP.SPEC[k][0] - 3.0 * SP.SPEC[k][1] for k in SP.SPEC] + [-25.0, -40.0, -25.0])
hi = np.array([SP.SPEC[k][0] + 3.0 * SP.SPEC[k][1] for k in SP.SPEC] + [25.0, 40.0, 25.0])
lo, hi = np.minimum(lo, x0 - 1e-6), np.maximum(hi, x0 + 1e-6)

def terms(x):
    P = dict(zip(names, x))
    vol = SV.part_scores(SV.occupancy(SV.all_items(P)), lab, near)
    out = {}
    for v in VIEWS:
        s = SP.silhouette(P, v, P["dx_" + v])
        out[v] = float((s & ART[v]).sum() / (s | ART[v]).sum())
    return vol, out

def loss(x):
    vol, out = terms(x)
    return wv * (1 - np.mean([r["overlap"] for r in vol.values()])) + (1 - wv) * (1 - np.mean(list(out.values()))) \
        + 0.003 * float((((x - x0) / span) ** 2).mean())

best = [loss(x0), x0.copy()]
def f(x):
    v = loss(x)
    if v < best[0]:
        best[:] = [v, np.array(x)]
    return v
v0, o0 = terms(x0); t0 = time.time()
for i in range(passes):
    prev = best[0]
    minimize(f, best[1], method="Powell", bounds=list(zip(lo, hi)), options={"maxiter": 1, "xtol": 1e-3, "ftol": 1e-5})
    v, o = terms(best[1])
    print(f"pass {i + 1}: loss {best[0]:.4f}  parts {np.mean([r['overlap'] for r in v.values()]):.4f}  outlines {np.mean(list(o.values())):.4f}  ({time.time() - t0:.0f}s)", flush=True)
    if prev - best[0] < 1e-4:
        break
v1, o1 = terms(best[1])
for g in v0:
    print(f"{g:9s} outline-model volume overlap {v0[g]['overlap']:.3f} -> {v1[g]['overlap']:.3f}")
print("outlines", {k: round(a, 3) for k, a in o0.items()}, "->", {k: round(a, 3) for k, a in o1.items()})
json.dump({"params": {k: round(float(a), 4) for k, a in zip(names, best[1])}}, open(dst, "w"), indent=1)
