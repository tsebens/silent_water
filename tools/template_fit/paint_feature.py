# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "scikit-image", "pillow"]
# ///
"""Fit a scripted painted feature (a panel of another finish on a surface) to where the source shows it (#2262).

    uv run paint_feature.py <parts/feature.py> <work_dir>

A painted feature is a flat outline held against the model: a rounded rectangle in a plane, painted onto whatever
surface of its host parts lies within DEPTH_M of that plane. The feature script names it:

    PAINT = "dark"                       # the finish: dark or trim
    HOSTS = ["hull"]                     # parts whose maps it is painted on
    ZONE = {"centre": [x, y, z], "radius": r}    # where to look, starboard side
    MIRROR = True                        # also painted at -X
    SOLIDS = ["Housing"]                 # optional: only on these solids of the hosts

    LIGHTNESS_BELOW = 20                 # optional, dark only: the Lab lightness that counts as the panel

The source's colour says where it is: the pixels of the hosts' baked base colour that sort into the feature's finish
(for dark, those darker than a split of the zone's own lightness, Otsu's unless LIGHTNESS_BELOW is given), placed in
space by the position maps (`bake_parts.py --kinds position`). Only the patch nearest the zone's middle counts. Their best-fit plane gives the frame (u runs
fore-aft or athwartships, v up or along the surface), and centre, half sizes and corner radius are tuned for the
largest overlap with them (intersection over union). Writes <work_dir>/paint/<name>.json, which godot_export.py
paints, and <name>.png: the zone's source colour seen square-on, the outline drawn over it; the right half marks in magenta the pixels sorted into the feature's finish.
"""
import argparse
import importlib.util
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import binary_closing, distance_transform_edt
from scipy.optimize import minimize
from skimage.filters import threshold_otsu
from skimage.measure import label

from godot_export import classify

DEPTH_M = 0.2


def inside(a: np.ndarray, b: np.ndarray, p: dict) -> np.ndarray:
    """Whether in-plane points lie in the rounded rectangle."""
    r = min(p["corner"], p["half_u"], p["half_v"])
    da, db = np.abs(a - p["u"]) - (p["half_u"] - r), np.abs(b - p["v"]) - (p["half_v"] - r)
    return np.hypot(np.maximum(da, 0), np.maximum(db, 0)) + np.minimum(np.maximum(da, db), 0) <= r


def covers(position: np.ndarray, feature: dict) -> np.ndarray:
    """Which pixels of a position map the feature paints."""
    o, u, v, n = (np.array(feature[k]) for k in ("origin", "axis_u", "axis_v", "normal"))
    hit = np.zeros(position.shape[:2], bool)
    for side in ((1, 1, 1), (-1, 1, 1)) if feature["mirror"] else ((1, 1, 1),):
        d = position * np.array(side, np.float32) - o
        hit |= inside(d @ u, d @ v, feature["shape"]) & (np.abs(d @ n) < feature["depth_m"])
    return hit


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("feature"); ap.add_argument("work")
    args = ap.parse_args()
    work = Path(args.work); name = Path(args.feature).stem
    spec = importlib.util.spec_from_file_location(name, args.feature); mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
    centre, radius = np.array(mod.ZONE["centre"], float), mod.ZONE["radius"]

    pts, is_feature, rgb, light = [], [], [], []
    for part in mod.HOSTS:
        pos = np.load(work / f"baked/{part}_position.npz")["position"]
        base, lab, kind = classify(work, part)
        ids = np.asarray(Image.open(work / f"baked/{part}_solid.png").convert("L"))
        zone = (np.linalg.norm(pos - centre, axis=-1) < radius) & (ids > 0) & (base.sum(-1) > 12)
        if getattr(mod, "SOLIDS", None):
            names = json.loads((work / f"baked/{part}_solids.json").read_text())
            zone &= np.isin(np.rint(ids / 20.0).astype(int), [names.index(s) + 1 for s in mod.SOLIDS if s in names])
        pts.append(pos[zone]); is_feature.append(kind[zone] == mod.PAINT); rgb.append(base[zone]); light.append(lab[zone][:, 0])
    pts, is_feature, rgb, light = np.vstack(pts).astype(float), np.concatenate(is_feature), np.vstack(rgb), np.concatenate(light)
    darker_than = None
    if mod.PAINT == "dark":             # a dark panel often sits among shaded paint: split the zone's own lightness instead
        darker_than = float(getattr(mod, "LIGHTNESS_BELOW", None) or threshold_otsu(light))
        is_feature = light < darker_than
    # Keep only the patch nearest the middle of the zone: its neighbours belong to other things.
    plane = np.linalg.svd(pts - pts.mean(0), full_matrices=False)[2]
    cell = radius / 150
    ij = np.rint((pts - centre) @ plane[:2].T / cell).astype(int) + 160
    grid = np.zeros((321, 321), bool); grid[ij[is_feature, 0], ij[is_feature, 1]] = True
    grid = binary_closing(grid, iterations=2)
    patches = label(grid, connectivity=1)
    middle = np.hypot(*(np.indices(grid.shape) - 160)) < 50
    counts = np.bincount(patches[middle & grid], minlength=patches.max() + 1); counts[0] = 0
    is_feature &= patches[ij[:, 0], ij[:, 1]] == counts.argmax()
    if is_feature.sum() < 50:
        raise SystemExit(f"{name}: the source shows almost no {mod.PAINT} in the zone")

    # The frame: the plane of the feature's own pixels, normal pointing away from the centreline.
    own = pts[is_feature]; origin = np.median(own, axis=0)
    n = np.linalg.svd(own - origin, full_matrices=False)[2][2]
    n *= np.sign(n @ (origin - [0, origin[1], origin[2]]) + 1e-9) or 1.0
    fore = np.array([0.0, 0.0, 1.0]) if abs(n[2]) < 0.8 else np.array([1.0, 0.0, 0.0])
    u = fore - n * (fore @ n); u /= np.linalg.norm(u); v = np.cross(n, u)
    near = np.abs((pts - origin) @ n) < DEPTH_M
    a, b, want = (pts[near] - origin) @ u, (pts[near] - origin) @ v, is_feature[near]

    lo_a, hi_a = np.quantile(a[want], [0.03, 0.97]); lo_b, hi_b = np.quantile(b[want], [0.03, 0.97])
    keys = ("u", "v", "half_u", "half_v", "corner")
    x0 = np.array([(lo_a + hi_a) / 2, (lo_b + hi_b) / 2, (hi_a - lo_a) / 2, (hi_b - lo_b) / 2, 0.25 * min(hi_a - lo_a, hi_b - lo_b)])

    def miss(x: np.ndarray) -> float:
        if x[2] <= 0.02 or x[3] <= 0.02 or x[4] < 0:
            return 1.0
        got = inside(a, b, dict(zip(keys, x)))
        return 1.0 - (got & want).sum() / max((got | want).sum(), 1)

    best = minimize(miss, x0, method="Powell", options={"xtol": 1e-3, "ftol": 1e-4})
    shape = {k: round(float(val), 3) for k, val in zip(keys, best.x)}
    shape["corner"] = round(min(shape["corner"], shape["half_u"], shape["half_v"]), 3)
    feature = {"name": name, "paint": mod.PAINT, "hosts": mod.HOSTS, "solids": getattr(mod, "SOLIDS", None), "mirror": bool(getattr(mod, "MIRROR", False)),
               "origin": origin.round(3).tolist(), "axis_u": u.round(4).tolist(), "axis_v": v.round(4).tolist(), "normal": n.round(4).tolist(),
               "depth_m": DEPTH_M, "shape": shape, "darker_than_lightness": darker_than and round(darker_than, 1), "overlap_with_source": round(1.0 - float(best.fun), 2),
               "overlap_at_first_guess": round(1.0 - miss(x0), 2)}
    (work / "paint").mkdir(exist_ok=True)
    (work / "paint" / f"{name}.json").write_text(json.dumps(feature, indent=1) + "\n")

    # The sheet: source colour square-on (v up), outline in white.
    scale = 420 / radius; size = int(2 * radius * scale)
    img = np.zeros((size, size, 3), np.uint8)
    col = ((a - np.median(a[want])) * scale + size / 2).astype(int); row = (size / 2 - (b - np.median(b[want])) * scale).astype(int)
    ok = (col >= 0) & (col < size) & (row >= 0) & (row < size)
    img[row[ok], col[ok]] = rgb[near][ok]
    seen = img.any(-1)
    fill = distance_transform_edt(~seen, return_distances=True, return_indices=True)
    img = np.where((fill[0] < 4)[:, :, None], img[fill[1][0], fill[1][1]], 0).astype(np.uint8)      # close the gaps between samples
    tint = np.zeros_like(img); tint[row[ok & want], col[ok & want]] = (255, 0, 255)
    marked = img.copy(); marked[tint.any(-1)] = (0.5 * marked[tint.any(-1)] + 0.5 * tint[tint.any(-1)]).astype(np.uint8)
    im = Image.fromarray(np.hstack([img, marked])); d = ImageDraw.Draw(im)
    x0p = (shape["u"] - shape["half_u"] - np.median(a[want])) * scale + size / 2; x1p = (shape["u"] + shape["half_u"] - np.median(a[want])) * scale + size / 2
    y0p = size / 2 - (shape["v"] + shape["half_v"] - np.median(b[want])) * scale; y1p = size / 2 - (shape["v"] - shape["half_v"] - np.median(b[want])) * scale
    d.rounded_rectangle([x0p, y0p, x1p, y1p], radius=shape["corner"] * scale, outline=(255, 255, 255), width=3)
    im.save(work / "paint" / f"{name}.png")
    print(json.dumps(feature, indent=1))


if __name__ == "__main__":
    main()
