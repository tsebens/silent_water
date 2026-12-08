"""Scale and place the Tripo suit against the art outlines, then voxelise its parts. (cadkit venv)"""
import json, math
import numpy as np
from PIL import Image, ImageDraw
from scipy.optimize import minimize
import meshio as M
parts = {k: v for k, v in M.load("out/tripo_parts.npz").items() if k.startswith("tripo_part")}
ART = {v: np.array(Image.open(f"out/art_mask_{v}.png")) > 127 for v in ("front", "side", "back")}
allv = np.concatenate([M.tripo_to_kiln(v)[t].reshape(-1, 3, 3) for v, t in parts.values()])
print("tripo raw bounds", allv.reshape(-1, 3).min(0).round(3), allv.reshape(-1, 3).max(0).round(3))

def sil(view, scale, dx, shift):
    im = Image.new("1", (400, 760), 0); d = ImageDraw.Draw(im)
    h = {"front": -allv[:, :, 2], "side": -(allv[:, :, 0] * scale + dx) / scale, "back": allv[:, :, 2]}[view]
    px = 200 + shift + h * scale * 333.0; py = 720 - allv[:, :, 1] * scale * 333.0
    for a, b in zip(px, py):
        d.polygon([(a[0], b[0]), (a[1], b[1]), (a[2], b[2])], fill=1)
    return np.array(im, bool)

def score(x):
    scale, dx = x
    tot = {}
    for v in ART:
        best = 0
        for sh in ((-3, 0, 3) if v != "side" else (0,)):
            s = sil(v, scale, dx, sh); best = max(best, (s & ART[v]).sum() / (s | ART[v]).sum())
        tot[v] = best
    return tot
f = lambda x: 1 - np.mean(list(score(x).values()))
r = minimize(f, [0.975, 0.0], method="Powell", bounds=[(0.9, 1.05), (-0.15, 0.15)], options={"xtol": 1e-3, "ftol": 1e-4})
print("scale, forward shift:", r.x.round(4), "outline IoU vs art:", {k: round(v, 4) for k, v in score(r.x).items()})
json.dump({"scale": float(r.x[0]), "dx": float(r.x[1])}, open("out/tripo_align.json", "w"))
vox = {}
for name, (v, t) in sorted(parts.items()):
    kv, t, loops = M.cap_holes(M.tripo_to_kiln(v, *r.x), t)
    occ, dis = M.voxelise(kv, t)
    vox[name] = occ
    print(f"{name}: {len(t)} tris, volume {occ.sum() * M.H ** 3 * 1000:.1f} L, ray disagreement {dis:.3f}, holes capped {sorted(loops, reverse=True)[:6]}, bounds {kv.min(0).round(2)} {kv.max(0).round(2)}")
np.savez_compressed("out/tripo_vox.npz", **vox)
