# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "scikit-image", "trimesh", "pillow", "networkx", "shapely", "mapbox-earcut"]
# ///
"""Fit a surface feature (a collar, a frame, a raised strip) to the relief and colour samples around it (#2262).

    uv run fit_feature.py <parts/feature.py> <relief_dir> <scripted_dir> <out_dir> [--extra <part.glb> ...] [--template <skin.glb>]

For details too shallow for the volume scorer. A feature sits on a host solid, and its script gives its heights over
that host: `frame` (its axis) and `profile` (height over the host at a radius from the axis). This works on relief.py's
samples nearest the host inside the feature's zone:

1. The host's own fit error there is several centimetres, more than the feature is tall. So a smooth surface is
   fitted to the relief of the plain samples around the feature (beyond SURROUND) and taken off all of them.
2. The script's numbers are tuned so `profile` runs through what is left, and snapped to their steps.
3. The number named in COLOUR_EDGE is then set where the two materials change over.
4. The feature is built on the host and the source's distance from the model is measured without it and with it.

Writes <feature>.glb, <feature>.json and sheet_<feature>.png: close-ups of the source surface, the model before, and
the model with the feature.
"""
import argparse
import json
import subprocess
from pathlib import Path

import numpy as np
import trimesh
from PIL import Image, ImageDraw, ImageFont
from scipy.optimize import minimize

from fit_part import load_part
from relief import Model, load_solids
from template_fit import load_mesh


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("part"); ap.add_argument("relief"); ap.add_argument("scripted"); ap.add_argument("out")
    ap.add_argument("--extra", nargs="*", default=[]); ap.add_argument("--template", default=None); ap.add_argument("--no-render", action="store_true")
    args = ap.parse_args()
    part, out = load_part(Path(args.part)), Path(args.out); out.mkdir(parents=True, exist_ok=True)
    d = np.load(Path(args.relief) / "relief.npz")
    pts, solid, mat, height = d["points"].astype(float), d["solid"], d["materials"][d["material"]], d["height"].astype(float)
    zone = (solid == list(d["solids"]).index(part.HOST)) & (np.linalg.norm(pts - np.array(part.ZONE["centre"]), axis=1) < part.ZONE["radius"])
    pts, mat, height = pts[zone], mat[zone], height[zone]
    keys = list(part.PARAMS)
    first, lo, hi, step = (np.array([part.PARAMS[k][i] for k in keys], float) for i in range(4))

    def polar(p: dict, q: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        centre, axis, e1, e2 = part.frame(p)
        rel = q - centre
        return np.hypot(rel @ e1, rel @ e2), rel @ e1, rel @ e2

    # 1. The host's local fit error: a quadratic through the relief of the plain samples around the feature.
    guess = dict(zip(keys, first))
    r, u, v = polar(guess, pts)
    terms = np.c_[np.ones_like(u), u, v, u * u, u * v, v * v]
    plain = (r > part.SURROUND) & (mat == "paint")
    w = np.ones(plain.sum())
    for _ in range(6):                                           # reweighted, so a stray lump among the plain samples counts little
        coef, *_ = np.linalg.lstsq(terms[plain] * w[:, None], height[plain] * w, rcond=None)
        w = 1 / np.maximum(np.abs(height[plain] - terms[plain] @ coef), 0.005)
    relief = height - terms @ coef
    own = r > part.INNER
    own_pts, own_relief = pts[own], relief[own]

    # 2. Tune the profile against the relief.
    def miss(x: np.ndarray) -> np.ndarray:
        p = dict(zip(keys, x))
        return np.abs(own_relief - part.profile(p, polar(p, own_pts)[0]))

    def loss(t: np.ndarray) -> float:
        x = lo + np.clip(t, 0, 1) * (hi - lo)
        bad = hasattr(part, "check") and not part.check(dict(zip(keys, x)))
        return float(miss(x).mean()) + 10 * float(np.abs(t - np.clip(t, 0, 1)).sum()) + (1.0 if bad else 0.0)

    best = minimize(loss, (first - lo) / (hi - lo), method="Powell", options={"xtol": 1e-3, "ftol": 1e-6, "maxfev": 6000})
    tuned = lo + np.clip(best.x, 0, 1) * (hi - lo)
    snapped = np.clip(np.round(tuned / step) * step, lo, hi)

    # 3. The colour edge: the radius that best splits the two materials.
    colour_fit = None
    if hasattr(part, "COLOUR_EDGE"):
        key, inside, outside = part.COLOUR_EDGE
        k = keys.index(key)
        p = dict(zip(keys, snapped)); rr = polar(p, pts)[0]
        band = (rr > part.INNER) & (rr < p.get("foot_radius", part.SURROUND))
        is_in = np.isin(mat, ["dark", "dark_warm"]) if inside == "dark" else mat == inside
        is_out = np.isin(mat, ["dark", "dark_warm"]) if outside == "dark" else mat == outside
        tries = np.arange(lo[k], hi[k] + 1e-9, step[k])
        right = [float(((rr < t) & is_in & band).sum() + ((rr >= t) & is_out & band).sum()) / band.sum() for t in tries]
        snapped[k] = tries[int(np.argmax(right))]; tuned[k] = snapped[k]
        colour_fit = {"number": key, "value": round(float(snapped[k]), 3), "samples_on_the_right_side": round(max(right), 2)}
    p = {k: round(float(v), 4) for k, v in zip(keys, snapped)}

    # 4. Build it on the host and measure.
    solids = load_solids(Path(args.scripted), args.extra)
    before = Model(solids)
    on_host = before.sid == before.names.index(part.HOST)
    meshes = part.build(p, before.pts[on_host], before.nrm[on_host])
    after = Model(solids + [(f"{part.NAME}/{n}", m) for n, m in meshes.items()])
    foot = polar(p, pts)[0] < p.get("foot_radius", part.SURROUND)
    inside = own & foot
    h0, _ = before.height(pts[inside]); h1, _ = after.height(pts[inside])
    base = terms[inside] @ coef                                    # the host's own error, which the feature is not meant to fix

    def cm(x: np.ndarray) -> dict:
        return {"mean": round(float(np.abs(x).mean() * 100), 2), "p95": round(float(np.quantile(np.abs(x), 0.95) * 100), 2)}

    report = {"part": part.NAME, "host": part.HOST, "mirror": part.MIRROR, "zone_samples": int(len(pts)), "feature_samples": int(inside.sum()),
              "host_error_in_zone_cm": cm(terms @ coef), "surround_noise_cm": cm(relief[plain]),
              "first_guess": {"params": dict(zip(keys, first.tolist())), "profile_miss_cm": cm(miss(first))},
              "tuned": {"params": {k: round(float(x), 4) for k, x in zip(keys, tuned)}, "profile_miss_cm": cm(miss(tuned)), "evaluations": int(best.nfev)},
              "snapped": {"params": p, "profile_miss_cm": cm(miss(snapped))},
              "no_feature_miss_cm": cm(own_relief[foot[own]]), "with_feature_miss_cm": cm(miss(snapped)[foot[own]]),
              "source_to_built_model_cm": {"without": cm(h0 - base), "with": cm(h1 - base)},
              "colour_edge": colour_fit, "triangles": {n: int(len(m.faces)) for n, m in meshes.items()}}
    scene = trimesh.Scene()
    for n, m in meshes.items():
        scene.add_geometry(m, node_name=n, geom_name=n)
    scene.export(out / f"{part.NAME}.glb")
    (out / f"{part.NAME}.json").write_text(json.dumps(report, indent=1) + "\n")
    print(json.dumps(report, indent=1))
    if args.no_render:
        return
    # Close-ups of the zone: everything within reach of its centre, cut out so the viewer frames it.
    centre, reach = np.array(part.ZONE["centre"]), part.ZONE["radius"] * 1.15

    def near(m: trimesh.Trimesh) -> trimesh.Trimesh:
        fine = trimesh.Trimesh(*trimesh.remesh.subdivide_to_size(m.vertices, m.faces, 0.08), process=False)
        keep = np.linalg.norm(fine.triangles_center - centre, axis=1) < reach
        return fine.submesh([np.flatnonzero(keep)], append=True) if keep.any() else None

    tint = {"trim": (214, 140, 50), "dark": (38, 45, 51)}
    rows = []
    if args.template:
        skin = load_mesh(Path(args.template))
        keep = (np.linalg.norm(skin.triangles_center - centre, axis=1) < reach) & (skin.triangles_center[:, 0] > 0)
        skin.submesh([np.flatnonzero(keep)], append=True).export(out / "zone_source.glb"); rows.append(("source", "Source surface"))
    for tag, extra, label in [("before", {}, "Scripted model, before"), ("after", meshes, f"Scripted model with the {part.NAME}")]:
        sc = trimesh.Scene()
        for n, m in solids:
            if m.vertices[:, 0].max() > 0 and (cut := near(m)) is not None:
                cut.visual = trimesh.visual.ColorVisuals(cut, face_colors=[128, 133, 138, 255]); sc.add_geometry(cut, geom_name=n)
        for n, m in extra.items():
            c = m.copy(); c.visual = trimesh.visual.ColorVisuals(c, face_colors=[*tint[part.MATERIALS[n]], 255]); sc.add_geometry(c, geom_name=n)
        sc.export(out / f"zone_{tag}.glb"); rows.append((tag, label))
    # The sheet: one row per model, the same four views looking at the feature's side of the sub.
    side = 270 if centre[0] > 0 else 90
    views = [["side", side, 5], ["fore", side + 50, 20], ["aft", side - 50, 20], ["above", side, 65]]
    viewer, cell = Path(__file__).parent / "viewer", (800, 600)
    sheet = Image.new("RGB", (cell[0] * len(views), (cell[1] + 50) * len(rows)), (42, 45, 49))
    draw, font = ImageDraw.Draw(sheet), ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 30)
    for i, (tag, label) in enumerate(rows):
        shots = out / f"zone_{tag}_views"; shots.mkdir(exist_ok=True)
        subprocess.run(["node", "shoot.js", str((out / f"zone_{tag}.glb").resolve()), str(shots.resolve()), json.dumps(views)], cwd=viewer, check=True, capture_output=True)
        draw.text((20, i * (cell[1] + 50) + 8), label, fill=(235, 235, 235), font=font)
        for j, (name, _, _) in enumerate(views):
            sheet.paste(Image.open(shots / f"{name}.png").resize(cell), (j * cell[0], i * (cell[1] + 50) + 50))
    sheet.save(out / f"sheet_{part.NAME}.png")


if __name__ == "__main__":
    main()
