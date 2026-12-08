# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "scikit-image", "trimesh", "pillow"]
# ///
"""Find regions of the template by colour, and fit the dome from its region (#2262).

    uv run regions.py <template_dir> <out_dir> [--clusters 6] [--seed x,y,z]

The template's shape says nothing about where glass ends and hull begins; its texture does. This carries the raw
mesh's texture onto the template's skin, groups the skin's colours, and splits each group into connected regions.
The region holding the seed point (default: the bow tip) is taken as the dome: a sphere is fitted to it and a plane to
its rim. Writes regions.json, dome.json, and GLBs coloured by texture, by group, and with the dome region marked.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
import trimesh
from scipy.cluster.vq import kmeans2
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree
from skimage.color import rgb2lab

from template_fit import load_mesh, render_sheet


def skin_colours(folder: Path, skin: trimesh.Trimesh) -> np.ndarray:
    """The raw mesh's base colour at each skin vertex (the port half reads the starboard half it was mirrored from)."""
    info = json.loads((folder / "template.json").read_text())
    raw = trimesh.load(info["source"], force="mesh", process=False)
    sign = np.array([-1.0, 1.0, -1.0]) if info.get("bow_plus_z") else np.ones(3)
    pts, face = trimesh.sample.sample_surface(raw, 4_000_000)
    bary = trimesh.triangles.points_to_barycentric(raw.triangles[face], pts)
    uv = (raw.visual.uv[raw.faces[face]] * bary[:, :, None]).sum(1)
    img = np.asarray(raw.visual.material.baseColorTexture.convert("RGB"))
    h, w = img.shape[:2]
    rgb = img[np.clip(((1 - uv[:, 1]) * (h - 1)).round().astype(int), 0, h - 1), np.clip((uv[:, 0] * (w - 1)).round().astype(int), 0, w - 1)]
    aligned = (np.asarray(pts) - np.array(info["centre"])) * info["scale"] * sign
    query = skin.vertices.copy()
    query[:, 0] = np.abs(query[:, 0]) if info["kept_side"] == "starboard" else -np.abs(query[:, 0])
    _, idx = cKDTree(aligned).query(query, k=6)
    return rgb[idx].mean(1)


def smooth_labels(points: np.ndarray, labels: np.ndarray, k: int, rounds: int = 2) -> np.ndarray:
    """Each vertex takes the commonest label among its neighbours, to clear speckle."""
    _, nb = cKDTree(points).query(points, k=16)
    for _ in range(rounds):
        votes = np.stack([(labels[nb] == c).sum(1) for c in range(k)], axis=1)
        labels = votes.argmax(1)
    return labels


def regions_of(skin: trimesh.Trimesh, labels: np.ndarray) -> np.ndarray:
    """A region id per vertex: connected patches of one label."""
    e = skin.edges_unique
    same = labels[e[:, 0]] == labels[e[:, 1]]
    n = len(skin.vertices)
    graph = coo_matrix((np.ones(same.sum()), (e[same, 0], e[same, 1])), shape=(n, n))
    return connected_components(graph, directed=False)[1]


def fit_sphere(p: np.ndarray) -> tuple[np.ndarray, float]:
    """Least-squares sphere with its centre held on the centreline (x = 0)."""
    a = np.c_[2 * p[:, 1], 2 * p[:, 2], np.ones(len(p))]
    (cy, cz, k), *_ = np.linalg.lstsq(a, (p ** 2).sum(1), rcond=None)
    return np.array([0.0, cy, cz]), float(np.sqrt(k + cy ** 2 + cz ** 2))


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("template"); ap.add_argument("out"); ap.add_argument("--clusters", type=int, default=6)
    ap.add_argument("--seed", default=None, help="x,y,z of a point on the dome (default: the bow tip)")
    ap.add_argument("--no-render", action="store_true")
    args = ap.parse_args()
    folder, out = Path(args.template), Path(args.out); out.mkdir(parents=True, exist_ok=True)
    skin = load_mesh(folder / "skin.glb")
    rgb = skin_colours(folder, skin)
    lab = rgb2lab(rgb[None] / 255.0)[0]
    centres, labels = kmeans2(lab, args.clusters, minit="++", seed=7)
    labels = smooth_labels(skin.vertices, labels, args.clusters)
    region = regions_of(skin, labels)
    area = np.zeros(len(skin.vertices)); np.add.at(area, skin.faces.ravel(), np.repeat(skin.area_faces / 3, 3))
    groups = []
    for c in range(args.clusters):
        m = labels == c
        groups.append({"group": c, "colour": "#%02x%02x%02x" % tuple(rgb[m].mean(0).round().astype(int)), "share_of_surface": round(float(area[m].sum() / area.sum()), 3),
                       "regions_over_0.05_m2": int((np.bincount(region[m], weights=area[m]) > 0.05).sum())})
    tip = np.array([float(v) for v in args.seed.split(",")]) if args.seed else skin.vertices[np.argmin(skin.vertices[:, 2] + 10 * np.abs(skin.vertices[:, 0]))]
    seed = int(np.argmin(np.linalg.norm(skin.vertices - tip, axis=1)))
    dome = region == region[seed]
    pts = skin.vertices[dome]
    centre, radius = fit_sphere(pts)
    err = np.abs(np.linalg.norm(pts - centre, axis=1) - radius)
    e = skin.edges_unique
    rim = np.unique(e[dome[e[:, 0]] != dome[e[:, 1]]])
    rp = skin.vertices[rim]
    # The rim is not flat: it is where the sphere shows through an oval window in the hull. Seen from ahead the rim
    # is that oval, so fit one to the rim's x and y (centred on the centreline): A x^2 + B y^2 + C y = 1.
    (ca, cb, cc), *_ = np.linalg.lstsq(np.c_[rp[:, 0] ** 2, rp[:, 1] ** 2, rp[:, 1]], np.ones(len(rp)), rcond=None)
    win_y = -cc / (2 * cb)
    scale = 1 + cb * win_y ** 2
    half_w, half_h = float(np.sqrt(scale / ca)), float(np.sqrt(scale / cb))
    oval_err = np.abs(np.sqrt((rp[:, 0] / half_w) ** 2 + ((rp[:, 1] - win_y) / half_h) ** 2) - 1) * (half_w + half_h) / 2
    result = {"seed_m": np.round(skin.vertices[seed], 3).tolist(), "group": int(labels[seed]), "colour": groups[int(labels[seed])]["colour"],
              "region_area_m2": round(float(area[dome].sum()), 2),
              "sphere": {"centre_m": np.round(centre, 3).tolist(), "radius_m": round(radius, 3),
                         "fit_error_cm": {"mean": round(float(err.mean() * 100), 2), "p95": round(float(np.quantile(err, 0.95) * 100), 2)}},
              "window": {"centre_y_m": round(float(win_y), 3), "half_width_m": round(half_w, 3), "half_height_m": round(half_h, 3),
                         "fit_error_cm": {"mean": round(float(oval_err.mean() * 100), 2), "p95": round(float(np.quantile(oval_err, 0.95) * 100), 2)},
                         "rim_z_m": [round(float(rp[:, 2].min()), 3), round(float(rp[:, 2].max()), 3)]}}
    (out / "regions.json").write_text(json.dumps({"groups": groups}, indent=1) + "\n")
    (out / "dome.json").write_text(json.dumps(result, indent=1) + "\n")
    np.savez_compressed(out / "skin_labels.npz", rgb=rgb.astype(np.uint8), group=labels.astype(np.uint8), dome=dome)
    def save(name: str, colours: np.ndarray, title: str) -> None:
        m = skin.copy(); m.visual.vertex_colors = np.c_[colours, np.full(len(colours), 255)].astype(np.uint8); m.export(out / f"{name}.glb")
        if not args.no_render:
            render_sheet(out / f"{name}.glb", out / f"sheet_{name}.png", title, None)
    save("skin_texture", rgb, "Template skin with the raw mesh's texture carried across")
    flat = np.array([[int(g["colour"][i:i + 2], 16) for i in (1, 3, 5)] for g in groups])[labels]
    save("skin_groups", flat, f"Template skin in {args.clusters} colour groups (each shown in its average colour)")
    mark = np.where(dome[:, None], np.array([[60, 150, 255]]), np.array([[150, 150, 150]]))
    mark[rim] = [255, 200, 0]
    save("skin_dome", mark, "Dome region found from colour (blue), its rim (yellow)")
    print(json.dumps({"groups": groups, "dome": result}, indent=1))


if __name__ == "__main__":
    main()
