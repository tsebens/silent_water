"""Exploratory: fit the thruster mount (bay ring, recess, yoke frame) to the cinematic art, camera and hull fixed
from the hull fit. Run (cadkit venv): python fit_mount.py <hull_fit.json> <out_dir>"""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy.optimize import least_squares

import art_trace as A
import mount as MT
import shape as S

ART_PATH = Path(__file__).resolve().parents[2] / "assets/media/render_style/style_4_cinematic.png"
RES = (1376, 768)
FREE = {"bay_z": (-1.0, 1.0), "bay_y": (-0.8, 0.8), "ring_r": (-0.4, 0.4), "inner_ratio": (-0.2, 0.13), "ring_v_ratio": (-0.2, 0.2),
        "frame_u": (-0.8, 0.8), "frame_v": (-0.8, 0.8), "frame_len": (-0.8, 1.0), "frame_h": (-0.7, 0.8), "frame_roll_deg": (-15, 15)}
CORNERS = ("aft_top", "fwd_top", "fwd_bottom", "aft_bottom")


def residuals(M, P, cam) -> dict:
    lm, t, r = MT.landmarks(M, P), A.MOUNT_LANDMARKS, {}
    for name in ("ring_outer", "ring_inner"):
        xy = S.project(lm[name], cam, RES)[0]
        got = {"left": xy[:, 0].min(), "right": xy[:, 0].max(), "top": xy[:, 1].min(), "bottom": xy[:, 1].max(),
               "left_at_y": xy[xy[:, 0].argmin(), 1], "right_at_y": xy[xy[:, 0].argmax(), 1],
               "top_at_x": xy[xy[:, 1].argmin(), 0], "bottom_at_x": xy[xy[:, 1].argmax(), 0]}
        for k, want in t[name].items():
            r[f"{name}_{k}"] = float(got[k] - want) * (0.3 if "_at_" in k else 1.0)   # tilt readings are rougher
    xy = S.project(lm["frame"], cam, RES)[0]
    for i, k in enumerate(CORNERS):
        r[f"frame_{k}_x"], r[f"frame_{k}_y"] = float(xy[i, 0] - t["frame"][k][0]), float(xy[i, 1] - t["frame"][k][1])
    return r


def overlay(M, P, cam, path):
    art = Image.open(ART_PATH).convert("RGB")
    d = ImageDraw.Draw(art)
    lm = MT.landmarks(M, P)
    for name in ("ring_outer", "ring_inner"):
        xy = S.project(lm[name], cam, RES)[0]
        d.line([tuple(p) for p in xy] + [tuple(xy[0])], fill=(255, 50, 50), width=1)
    for verts, quads in [MT.build(M, P)["mount_frame"]]:
        xy = S.project(verts, cam, RES)[0]
        for q in xy[quads]:
            d.line([tuple(p) for p in q] + [tuple(q[0])], fill=(255, 50, 50), width=1)
    t = A.MOUNT_LANDMARKS
    for x, y in t["frame"].values():
        d.ellipse([x - 3, y - 3, x + 3, y + 3], outline=(255, 255, 0))
    for name in ("ring_outer", "ring_inner"):
        for k, val in t[name].items():
            if k in ("left", "right"):
                d.line([(val, 300), (val, 340)], fill=(255, 255, 0))
            else:
                d.line([(620, val), (670, val)], fill=(255, 255, 0))
    box = (500, 160, 790, 480)
    art.crop(box).resize(((box[2] - box[0]) * 3, (box[3] - box[1]) * 3), Image.LANCZOS).save(path)


def main():
    hull = json.loads(Path(sys.argv[1]).read_text())
    out = Path(sys.argv[2]); out.mkdir(parents=True, exist_ok=True)
    cam = hull["camera"]
    P = S.defaults(Path(__file__).parent / "scout_program_6m.yaml")
    P.update({k: (np.array(v) if isinstance(v, list) else v) for k, v in hull["shape"].items()})
    M0 = dict(MT.DEFAULTS, bay_z=hull["shape"]["bay_z"], bay_y=hull["shape"]["bay_y"], ring_r=hull["shape"]["bay_r"])
    names = list(FREE)
    x0 = np.array([M0[k] for k in names])
    f = lambda x: np.array(list(residuals(dict(M0, **dict(zip(names, x))), P, cam).values()))
    lo, hi = x0 + [FREE[k][0] for k in names], x0 + [FREE[k][1] for k in names]
    print("start rms px", round(float(np.sqrt((f(x0) ** 2).mean())), 2))
    r = least_squares(f, x0, bounds=(lo, hi), diff_step=1e-3)
    M = dict(M0, **dict(zip(names, r.x)))
    res = residuals(M, P, cam)
    print("end rms px", round(float(np.sqrt((r.fun ** 2).mean())), 2))
    overlay(M, P, cam, out / "mount_overlay.png")
    (out / "mount_fit.json").write_text(json.dumps({"mount": {k: round(float(v), 4) for k, v in M.items()}, "residuals_px": res}, indent=1))
    print(json.dumps({k: round(float(v), 3) for k, v in M.items()}))
    print(json.dumps({k: round(v, 1) for k, v in res.items()}))


if __name__ == "__main__":
    main()
