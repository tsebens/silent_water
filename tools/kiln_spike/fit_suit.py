"""Fit the suit's key dimensions to the turnaround's three outlines. python fit_suit.py [iterations] (cadkit venv)"""
import json, sys, time
import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt
from scipy.optimize import minimize
import suit_params as SP

VIEWS = ("front", "side", "back")
ART = {v: np.array(Image.open(f"out/art_mask_{v}.png")) > 127 for v in VIEWS}
WEIGHT = {v: 1.0 + (distance_transform_edt(ART[v]) + distance_transform_edt(~ART[v])) / 5.0 for v in VIEWS}
names = list(SP.SPEC) + ["dx_front", "dx_side", "dx_back"]
x0 = np.array([SP.SPEC[k][0] for k in SP.SPEC] + [0.0, 0.0, 0.0])
span = np.array([SP.SPEC[k][1] for k in SP.SPEC] + [25.0, 40.0, 25.0])


def terms(x):
    P = dict(zip(names, x))
    miss, ious = 0.0, {}
    for v in VIEWS:
        s = SP.silhouette(P, v, P["dx_" + v])
        miss += float(((s ^ ART[v]) * WEIGHT[v]).sum() / ART[v].sum())
        ious[v] = float((s & ART[v]).sum() / (s | ART[v]).sum())
    reg = 0.02 * float((((x - x0) / span) ** 2).mean())
    return miss / 3 + reg, ious


def main():
    iters = int(sys.argv[1]) if len(sys.argv) > 1 else 6
    best = [terms(x0)[0], x0.copy()]
    print("start", round(best[0], 4), {k: round(v, 4) for k, v in terms(x0)[1].items()}, flush=True)
    def f(x):
        v = terms(x)[0]
        if v < best[0]:
            best[:] = [v, np.array(x)]
        return v
    t0 = time.time()
    for it in range(iters):
        minimize(f, best[1], method="Powell", bounds=list(zip(x0 - span, x0 + span)), options={"maxiter": 1, "xtol": 1e-3, "ftol": 1e-5})
        v, ious = terms(best[1])
        print(f"iter {it + 1}: loss {v:.4f}", {k: round(q, 4) for k, q in ious.items()}, f"({time.time() - t0:.0f}s)", flush=True)
    P = {k: round(float(v), 4) for k, v in zip(names, best[1])}
    json.dump({"params": P, "iou_proxy": terms(best[1])[1]}, open("out/suit_fit.json", "w"), indent=1)
    sheet = np.zeros((760, 1200, 3), np.uint8)
    for i, v in enumerate(VIEWS):
        s = SP.silhouette(P, v, P["dx_" + v])
        c = np.zeros((760, 400, 3), np.uint8) + 40
        c[ART[v] & s] = (120, 200, 160); c[ART[v] & ~s] = (230, 80, 80); c[~ART[v] & s] = (80, 120, 240)
        sheet[:, i * 400:(i + 1) * 400] = c
    Image.fromarray(sheet).save("out/suit_fit_masks.png")


if __name__ == "__main__":
    main()
