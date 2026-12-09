"""Exploratory: fit the side thruster's key dimensions and placement to its outline in the cinematic art, with the
camera fixed from the hull fit. Run (cadkit venv): python fit_thruster.py <hull_fit.json> <out_dir> [iterations] [mount_fit.json]
With a mount fit, the pod is held in the yoke (centre on the yoke's centre line) and only slides along it."""
import json
import sys
import time
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy.ndimage import distance_transform_edt
from scipy.optimize import minimize

import art_trace as A
import shape as S
import thruster as TH
import mount as MT

ART_PATH = Path(__file__).resolve().parents[2] / "assets/media/render_style/style_4_cinematic.png"
RES = (1376, 768)
BOX = (420, 220, 730, 410)          # the part of the frame compared (pixels)
K = 3                               # masks are compared at 3x there: the pod is small
FREE = {"body_len": (-0.8, 0.9), "h_aft": (-0.4, 0.5), "h_front": (-0.4, 0.5), "exponent": (-1.3, 2.5),
        "noz_len": (-0.4, 0.8), "noz_d": (-0.35, 0.4), "lip_len": (-0.2, 0.4), "lip_scale": (-0.2, 0.1),
        "cy": (-0.8, 0.8), "cz": (-1.5, 1.5), "yaw_deg": (-25, 25), "pitch_deg": (-15, 15)}
SIZE = ((BOX[2] - BOX[0]) * K, (BOX[3] - BOX[1]) * K)


def to_mask_xy(xy):
    return (np.asarray(xy, float) - BOX[:2]) * K


def mask_of(polys) -> np.ndarray:
    im = Image.new("1", SIZE, 0)
    d = ImageDraw.Draw(im)
    for p in polys:
        d.polygon(to_mask_xy(p).ravel().tolist(), fill=1)
    return np.array(im, bool)


ART = mask_of([A.THRUSTER_OUTLINE])
WEIGHT = 1.0 + (distance_transform_edt(ART) + distance_transform_edt(~ART)) / (6.0 * K)


def silhouette(T, cam):
    polys = []
    for verts, quads in TH.build(T).values():
        xy, _ = S.project(verts, cam, RES)
        polys += list(xy[quads])
    return mask_of(polys)


def landmark_errors(T, cam):
    lm, t, e = TH.landmarks(T), A.THRUSTER_LANDMARKS, {}
    r = S.project(lm["intake"], cam, RES)[0]
    c = (r.min(0) + r.max(0)) / 2
    e["intake_centre"] = float(np.hypot(*(c - t["intake"]["centre"])))
    e["intake_width"] = float(np.ptp(r[:, 0]) - t["intake"]["width"])
    e["intake_height"] = float(np.ptp(r[:, 1]) - t["intake"]["height"])
    e["nozzle_left"] = float(S.project(lm["nozzle_end"], cam, RES)[0][:, 0].min() - t["nozzle_left"])
    e["collar_x"] = float(S.project(lm["collar_top"], cam, RES)[0][0, 0] - t["collar_x"])
    return e


SEAT = None      # (mount numbers, hull numbers) when the pod is held in the yoke


def terms(x, names, T0, cam):
    T = dict(T0, **dict(zip(names, x)))
    if SEAT:
        T["cx"], T["cy"], T["cz"] = (float(q) for q in MT.pod_seat(SEAT[0], SEAT[1], T["slide"]))
    sil = silhouette(T, cam)
    miss = float(((sil ^ ART) * WEIGHT).sum() / ART.sum())
    iou = float((sil & ART).sum() / (sil | ART).sum())
    e = landmark_errors(T, cam)
    return miss + 0.0004 * sum(v * v for v in e.values()) / len(e), {"miss": miss, "iou": iou, "landmarks_px": e}, T


def overlay(T, cam, path):
    art = Image.open(ART_PATH).convert("RGBA")
    big = Image.new("L", RES, 0)
    d = ImageDraw.Draw(big)
    for verts, quads in TH.build(T, na=64).values():
        for q in S.project(verts, cam, RES)[0][quads]:
            d.polygon(q.ravel().tolist(), fill=255)
    edge = big.filter(ImageFilter.FIND_EDGES)
    tint = Image.new("RGBA", RES, (0, 255, 200, 0)); tint.putalpha(big.point(lambda v: 60 if v else 0))
    out = Image.alpha_composite(art, tint)
    red = Image.new("RGBA", RES, (255, 50, 50, 255)); red.putalpha(edge)
    out = Image.alpha_composite(out, red)
    ImageDraw.Draw(out).line(A.THRUSTER_OUTLINE + [A.THRUSTER_OUTLINE[0]], fill=(255, 255, 0, 255), width=1)
    pad = 40
    out.convert("RGB").crop((BOX[0] - pad, BOX[1] - pad, BOX[2] + pad, BOX[3] + pad)).resize(
        ((BOX[2] - BOX[0] + 2 * pad) * 3, (BOX[3] - BOX[1] + 2 * pad) * 3), Image.LANCZOS).save(path)


def main():
    hull = json.loads(Path(sys.argv[1]).read_text())
    out = Path(sys.argv[2]); out.mkdir(parents=True, exist_ok=True)
    iters = int(sys.argv[3]) if len(sys.argv) > 3 else 8
    cam, T0 = hull["camera"], dict(TH.DEFAULTS)
    global SEAT
    if len(sys.argv) > 4:        # a mount fit: hold the pod's centre in the yoke, free to slide along it
        P = S.defaults(Path(__file__).parent / "scout_program_6m.yaml")
        P.update({k: (np.array(v) if isinstance(v, list) else v) for k, v in hull["shape"].items()})
        SEAT = (dict(MT.DEFAULTS, **json.loads(Path(sys.argv[4]).read_text())["mount"]), P)
        FREE.pop("cy"); FREE.pop("cz"); FREE["slide"] = (-0.8, 0.8); T0["slide"] = 0.0
    names = list(FREE)
    x0 = np.array([T0[n] for n in names])
    bounds = [(T0[n] + FREE[n][0], T0[n] + FREE[n][1]) for n in names]
    v0, info0, _ = terms(x0, names, T0, cam)
    print("start", round(v0, 4), round(info0["iou"], 4), flush=True)
    overlay(T0, cam, out / "thruster_overlay_start.png")
    best = [v0, x0]
    def f(x):
        v = terms(x, names, T0, cam)[0]
        if v < best[0]:
            best[:] = [v, np.array(x)]
        return v
    t0 = time.time()
    for it in range(iters):
        minimize(f, best[1], method="Powell", bounds=bounds, options={"maxiter": 1, "xtol": 1e-3, "ftol": 1e-5})
        v, info, _ = terms(best[1], names, T0, cam)
        print(f"iter {it + 1}: loss {v:.4f} iou {info['iou']:.4f} ({time.time() - t0:.0f}s)", flush=True)
    v, info, T = terms(best[1], names, T0, cam)
    overlay(T, cam, out / "thruster_overlay_end.png")
    (out / "thruster_fit.json").write_text(json.dumps(
        {"camera": cam, "thruster": {k: round(float(x), 4) for k, x in T.items()}, "start": info0, "end": info}, indent=1))
    if SEAT:
        info["clearance_m"] = MT.clearance(SEAT[0], SEAT[1], np.concatenate([v for v, _ in TH.build(T).values()]))
    print(json.dumps({"thruster": {k: round(float(x), 3) for k, x in T.items()}, "end": info}, default=float))


if __name__ == "__main__":
    main()
