# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "scikit-image", "trimesh", "pillow", "networkx"]
# ///
"""Split a template into parts by the colours its source was painted in (#2266).

    uv run colour_split.py <template_dir> <colour_key.json> <out_dir>

For a subject whose concept art was repainted as a parts diagram before it went to the image-to-3D model: every part
one saturated colour (docs/template_fit.md, "Colour-coded art"). The mesh then carries the parts list on its surface,
all the way round, and no part has to be guessed from shape.

<colour_key.json> names the parts: {"<part>": {"colour": "#rrggbb", "mirror": true|false, "abs_x_min": m,
"abs_x_max": m,
"max_depth_m": m}}. `colour` is the colour asked for in the art, or better the one the mesh came back with. `mirror`
marks a part that exists once per side (an arm). The optional `abs_x_*` bounds keep a part to a band of distance
from the centre plane, to tell apart two parts that came back the same colour (hands and a backpack). The optional
`max_depth_m` is for a thin part lying on the surface (a hose): it owns nothing deeper inside the figure than that.

Each sample of the source's surface goes to the part whose colour is nearest, comparing mostly hue and saturation so
that shading does not move it (lightness counts for LIGHTNESS_WEIGHT). Each filled voxel of the template then takes
the label of the nearest surface sample, so a part owns the volume behind its own surface. Specks (pieces of a part
smaller than MIN_PIECE_L litres) are given to whatever surrounds them. Writes parts.npz (a label per voxel),
parts.glb (the skin in the key's colours), parts.json (volume and bounds of each part), and lumps/<part>/solid.npz
with skin.glb, the layout fit_part.py reads; a mirrored part's lump is its +X copy.
"""
import argparse
import json
from pathlib import Path

import numpy as np
import trimesh
from scipy import ndimage as ndi
from scipy.spatial import cKDTree
from skimage.color import rgb2lab
from skimage.measure import label

from template_fit import Grid, load_template, skin

LIGHTNESS_WEIGHT = 0.35
MIN_PIECE_L = 0.15
SAMPLES = 3_000_000


def weighted_lab(rgb: np.ndarray) -> np.ndarray:
    lab = rgb2lab(np.asarray(rgb, float).reshape(-1, 1, 3) / 255.0).reshape(-1, 3)
    return lab * [LIGHTNESS_WEIGHT, 1.0, 1.0]


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("template"); ap.add_argument("key"); ap.add_argument("out")
    args = ap.parse_args()
    folder, out = Path(args.template), Path(args.out); out.mkdir(parents=True, exist_ok=True)
    key = json.loads(Path(args.key).read_text())
    names = list(key)
    tint = np.array([[int(key[n]["colour"][i:i + 2], 16) for i in (1, 3, 5)] for n in names])
    solid, grid, _ = load_template(folder)
    info = json.loads((folder / "template.json").read_text())
    half = solid.shape[0] // 2

    # The source's surface, in the template's frame, with its colour.
    raw = trimesh.load(info["source"], force="mesh", process=False)
    sign = np.array([-1.0, 1.0, -1.0]) if info.get("bow_plus_z") else np.ones(3)
    pts, face = trimesh.sample.sample_surface(raw, SAMPLES)
    bary = trimesh.triangles.points_to_barycentric(raw.triangles[face], pts)
    uv = (raw.visual.uv[raw.faces[face]] * bary[:, :, None]).sum(1)
    img = np.asarray(raw.visual.material.baseColorTexture.convert("RGB"))
    h, w = img.shape[:2]
    rgb = img[np.clip(((1 - uv[:, 1]) * (h - 1)).round().astype(int), 0, h - 1), np.clip((uv[:, 0] * (w - 1)).round().astype(int), 0, w - 1)]
    pts = (np.asarray(pts) - np.array(info["centre"])) * info["scale"] * sign
    side = pts[:, 0] >= 0 if info["kept_side"] == "starboard" else pts[:, 0] <= 0
    pts, rgb = pts[side], rgb[side]
    pts[:, 0] = np.abs(pts[:, 0])                                              # work on +X; the template is its own mirror image

    dist = np.linalg.norm(weighted_lab(rgb)[:, None, :] - weighted_lab(tint)[None], axis=2)
    for i, n in enumerate(names):
        lo, hi = key[n].get("abs_x_min", 0.0), key[n].get("abs_x_max", np.inf)
        dist[(pts[:, 0] < lo) | (pts[:, 0] > hi), i] = np.inf
    sample_label = dist.argmin(1)

    # Every filled voxel on +X takes the nearest surface sample's label.
    idx = np.argwhere(solid[half:]); idx[:, 0] += half
    centres = grid.origin + (idx + 0.5) * grid.pitch
    _, nearest = cKDTree(pts).query(centres, workers=-1)
    lab = np.full(solid.shape, -1, np.int16)
    lab[idx[:, 0], idx[:, 1], idx[:, 2]] = sample_label[nearest]
    # Specks go to their surroundings.
    least = MIN_PIECE_L / 1000.0 / grid.pitch ** 3
    keep = np.zeros(solid.shape, bool)
    for i in range(len(names)):
        pieces = label(lab == i, connectivity=1)
        sizes = np.bincount(pieces.ravel()); sizes[0] = 0
        keep |= (sizes >= least)[pieces]
    # A thin part (a hose) cannot own volume deep inside the figure: past its max_depth_m, the voxels go to a neighbour.
    depth = ndi.distance_transform_edt(solid) * grid.pitch
    for i, n in enumerate(names):
        if "max_depth_m" in key[n]:
            keep &= ~((lab == i) & (depth > key[n]["max_depth_m"]))
    near = ndi.distance_transform_edt(~keep, return_distances=False, return_indices=True)
    lost = (lab >= 0) & ~keep
    lab[lost] = lab[tuple(n[lost] for n in near)]
    lab[:half] = lab[half:][::-1]
    np.savez_compressed(out / "parts.npz", part=lab, names=np.array(names))

    # The skin in the key's colours.
    mesh = skin(solid, grid)
    cell = np.clip(np.floor((mesh.triangles_center - mesh.face_normals * grid.pitch * 0.5 - grid.origin) / grid.pitch).astype(int), 0, np.array(solid.shape) - 1)
    face_part = lab[cell[:, 0], cell[:, 1], cell[:, 2]]
    miss = face_part < 0
    if miss.any():
        fill = ndi.distance_transform_edt(lab < 0, return_distances=False, return_indices=True)
        face_part[miss] = lab[tuple(n[cell[miss, 0], cell[miss, 1], cell[miss, 2]] for n in fill)]
    mesh.visual.face_colors = np.c_[tint[face_part], np.full(len(face_part), 255)].astype(np.uint8)
    mesh.export(out / "parts.glb")

    report = {}
    for i, n in enumerate(names):
        lump = lab == i
        if key[n].get("mirror"):
            lump[:half] = False
        if not lump.any():
            report[n] = {"volume_litres": 0.0}; continue
        box = ndi.find_objects(lump.astype(np.uint8))[0]
        base = np.array([max(b.start - 12, 0) for b in box])
        part = lump[tuple(slice(max(b.start - 12, 0), b.stop + 12) for b in box)]
        d = out / "lumps" / n; d.mkdir(parents=True, exist_ok=True)
        lg = Grid(grid.origin + base * grid.pitch, part.shape, grid.pitch)
        np.savez_compressed(d / "solid.npz", solid=part, origin=lg.origin, shape=lg.shape, pitch=lg.pitch)
        skin(part, lg).export(d / "skin.glb")
        lo = grid.origin + np.array([b.start for b in box]) * grid.pitch; hi = grid.origin + np.array([b.stop for b in box]) * grid.pitch
        report[n] = {"volume_litres": round(float(lump.sum() * grid.pitch ** 3 * 1000), 1), "pieces": int(label(lump, connectivity=1).max()),
                     "mirror": bool(key[n].get("mirror")), "min_m": lo.round(3).tolist(), "max_m": hi.round(3).tolist(),
                     "surface_share": round(float((sample_label == i).mean()), 3)}
    (out / "parts.json").write_text(json.dumps(report, indent=1) + "\n")
    print(json.dumps(report, indent=1))


if __name__ == "__main__":
    main()
