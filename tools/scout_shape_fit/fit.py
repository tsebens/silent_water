"""Exploratory: fit the scout shell and camera to the cinematic art's outline and landmarks.

Run (cadkit venv, for scipy): python fit.py <program.yaml> <out_dir> [iterations]
Writes <out_dir>/fit.json (camera + shape numbers) and fit_overlay_{start,end}.png.
"""
import json
import sys
import time
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import distance_transform_edt
from scipy.optimize import minimize

import art_trace as A
import shape as S

ART_PATH = Path(__file__).resolve().parents[2] / "assets/media/render_style/style_4_cinematic.png"
RES = (1376, 768)
K = 0.5                                   # masks are compared at half size
SIZE = (int(RES[0] * K), int(RES[1] * K))
CAM0 = {"azimuth_deg": 36.0, "elevation_deg": 7.0, "distance_m": 22.0, "shift_x": -0.042, "shift_y": 0.0,
        "focal_mm": 50.0, "target": (-0.6, 0.0, -0.2)}

# name -> (lower, upper) as offsets from the start value; arrays get one entry per element
FREE_CAM = {"azimuth_deg": (-12, 12), "elevation_deg": (-6, 8), "distance_m": (-8, 10), "shift_x": (-0.1, 0.1),
            "shift_y": (-0.1, 0.1), "focal_mm": (-15, 30)}
FREE = {"top": (-0.9, 0.9), "bot": (-0.9, 0.9), "wscale": (-0.2, 0.25), "frac_off": (-0.12, 0.12), "zscale": (-0.2, 0.2),
        "lip_len": (-0.7, 1.2), "lip_r": (-0.5, 0.6), "lip_cy": (-0.6, 0.6), "lip_hw": (-0.5, 0.5), "sweep": (-1.2, 1.2),
        "dome_fwd": (-0.7, 1.0), "dome_back": (-0.8, 1.5),  
        "duct_cy": (-0.6, 0.6), "duct_z": (-1.2, 1.2), "duct_d": (-0.6, 0.8), "duct_len": (-0.9, 0.9),
        "deck_z0": (-1.5, 2.0), "deck_z1": (-1.5, 1.0), "deck_hw": (-0.5, 0.7), "deck_top": (-0.4, 0.4), "deck_th": (-0.3, 0.4),
        "bay_z": (-2.0, 2.0), "bay_y": (-1.2, 1.2), "bay_r": (-0.6, 0.6)}


def poly_mask(polys) -> np.ndarray:
    im = Image.new("1", SIZE, 0)
    d = ImageDraw.Draw(im)
    for p in polys:
        d.polygon([(x * K, y * K) for x, y in p], fill=1)
    return np.array(im, bool)


ART = poly_mask([A.OUTLINE])
KEEP = ART | ~poly_mask(A.IGNORE)        # ignore only outside the traced outline: the hull under a pod still counts
WEIGHT = (1.0 + (distance_transform_edt(ART) + distance_transform_edt(~ART)) / 6.0) * np.where(KEEP, 1.0, 0.25)   # far misses cost more


def silhouette(P: dict, cam: dict) -> np.ndarray:
    im = Image.new("1", SIZE, 0)
    d = ImageDraw.Draw(im)
    for verts, quads in S.build(P).values():
        xy, _ = S.project(verts, cam, RES)
        for q in (xy * K)[quads]:
            d.polygon(q.ravel().tolist(), fill=1)
    return np.array(im, bool)


def landmark_errors(P: dict, cam: dict) -> dict:
    lm = S.landmarks(P)
    e = {}
    xy, _ = S.project(lm["side_cut"], cam, RES)
    e["side_cut"] = float(np.hypot(*(xy - A.LANDMARKS["side_cut"])))
    b, t = S.project(lm["bay"], cam, RES)[0], A.LANDMARKS["bay"]
    e["bay_centre"] = float(np.hypot(*(b[0] - t["centre"])))
    e["bay_width"] = float(abs(b[1, 0] - b[2, 0]) - t["width"])
    e["bay_height"] = float(abs(b[3, 1] - b[4, 1]) - t["height"])
    r, t = S.project(lm["duct_rim"], cam, RES)[0], A.LANDMARKS["duct_rim"]
    e["duct_left"] = float(r[:, 0].min() - t["left"])
    e["duct_centre_y"] = float(r[:, 1].mean() - t["centre_y"])
    e["duct_height"] = float(np.ptp(r[:, 1]) - t["height"])
    return e


class Problem:
    def __init__(self, P0: dict):
        self.P0, self.z0 = P0, P0["z"].copy()
        self.slots, x0, lo, hi = [], [], [], []
        for name, (a, b) in list(FREE_CAM.items()) + list(FREE.items()):
            src = CAM0 if name in FREE_CAM else P0
            start = np.atleast_1d(np.array(src.get(name, 1.0), float))
            self.slots.append((name, len(start)))
            x0 += list(start); lo += list(start + a); hi += list(start + b)
        self.x0, self.bounds = np.array(x0), list(zip(lo, hi))
        self.best = (1e9, None)

    def unpack(self, x):
        P, cam, i = dict(self.P0), dict(CAM0), 0
        for name, n in self.slots:
            v = x[i] if n == 1 else np.array(x[i:i + n]); i += n
            (cam if name in FREE_CAM else P)[name] = v
        P["z"] = self.z0[-1] - (self.z0[-1] - self.z0) * P.pop("zscale")     # stretch the body from the tail end
        return P, cam

    def terms(self, x):
        P, cam = self.unpack(x)
        sil = silhouette(P, cam)
        miss = float(((sil ^ ART) * WEIGHT).sum() / ART.sum())
        iou = float((sil & ART).sum() / ((sil | ART) & KEEP).sum())
        e = landmark_errors(P, cam)
        lm = 0.0002 * sum(v * v for v in e.values()) / len(e)
        smooth = 0.05 * float((np.diff(P["top"], 2) ** 2).mean() + (np.diff(P["bot"], 2) ** 2).mean())
        prior = (0.0 if "wscale" not in FREE else 0.5 * (P["wscale"] - 1) ** 2) + 0.00002 * (cam["focal_mm"] - 50) ** 2
        return miss + lm + smooth + prior, {"miss": miss, "iou": iou, "landmarks_px": e}

    def __call__(self, x):
        v, _ = self.terms(x)
        if v < self.best[0]:
            self.best = (v, np.array(x))
        return v


def overlay(P, cam, path):
    art = Image.open(ART_PATH).convert("RGBA")
    big = Image.new("L", RES, 0)
    d = ImageDraw.Draw(big)
    for verts, quads in S.build(P, ns=72, na=72).values():
        xy, _ = S.project(verts, cam, RES)
        for q in xy[quads]:
            d.polygon(q.ravel().tolist(), fill=255)
    from PIL import ImageFilter
    edge = big.filter(ImageFilter.FIND_EDGES).filter(ImageFilter.MaxFilter(3))
    tint = Image.new("RGBA", RES, (0, 255, 200, 0)); tint.putalpha(big.point(lambda v: 50 if v else 0))
    out = Image.alpha_composite(art, tint)
    red = Image.new("RGBA", RES, (255, 50, 50, 255)); red.putalpha(edge)
    out = Image.alpha_composite(out, red)
    dd = ImageDraw.Draw(out)
    dd.line(A.OUTLINE + [A.OUTLINE[0]], fill=(255, 255, 0, 255), width=1)
    lm = S.landmarks(P)
    for pts in (np.atleast_2d(lm["side_cut"]), lm["bay"], lm["duct_rim"]):
        for x, y in S.project(pts, cam, RES)[0]:
            dd.ellipse([x - 3, y - 3, x + 3, y + 3], outline=(0, 255, 0, 255))
    out.convert("RGB").save(path)


def main():
    prog, out = Path(sys.argv[1]), Path(sys.argv[2])
    iters = int(sys.argv[3]) if len(sys.argv) > 3 else 4
    P0 = S.defaults(prog)
    import os
    if os.environ.get("FIXW"):
        P0["wscale"] = float(os.environ["FIXW"]); FREE.pop("wscale")
    pb = Problem(P0)
    v0, info0 = pb.terms(pb.x0)
    print("start", round(v0, 4), json.dumps(info0, default=float)[:400], flush=True)
    overlay(*pb.unpack(pb.x0), out / "fit_overlay_start.png")
    x, t0 = pb.x0, time.time()
    for it in range(iters):
        r = minimize(pb, x, method="Powell", bounds=pb.bounds, options={"maxiter": 1, "xtol": 1e-3, "ftol": 1e-5})
        x = pb.best[1]
        v, info = pb.terms(x)
        print(f"iter {it + 1}: loss {v:.4f} iou {info['iou']:.4f} miss {info['miss']:.4f} ({time.time() - t0:.0f}s, {r.nfev} evals)", flush=True)
    P, cam = pb.unpack(x)
    v, info = pb.terms(x)
    overlay(P, cam, out / "fit_overlay_end.png")
    P["dome_ax"], P["dome_ay"] = S.seat_dome(P, S.curves(P))
    dump = {"camera": cam, "shape": {k: (np.round(v, 4).tolist() if isinstance(v, np.ndarray) else round(float(v), 4)) for k, v in P.items()},
            "start": info0, "end": info}
    (out / "fit.json").write_text(json.dumps(dump, indent=1, default=float))
    print(json.dumps(info, indent=1, default=float))


if __name__ == "__main__":
    main()
