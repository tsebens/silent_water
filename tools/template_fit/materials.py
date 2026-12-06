# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "scikit-image", "trimesh", "pillow", "networkx"]
# ///
"""Give each scripted solid a material from the template's colour groups, and list the painted features on it (#2262).

    uv run materials.py <template_dir> <regions_dir> <scripted_dir> <out_dir> [--extra <part.glb> ...] [--no-render]

regions.py sorted the template skin into colour groups. Shading baked into the texture splits one paint into several
groups, so the groups are first merged into materials by lightness and warmth (MATERIALS below). Then, for each solid
of the scripted model, the part of its surface that shows on the skin is looked up in those materials:

- its main material, and what share of the showing surface that covers (how pure the solid is);
- its features: connected patches of any other material over MIN_FEATURE_M2, each with its size and place. These are
  the things one material per solid loses: trim stripes, window rings, dark panels.

Writes materials.json and materials.md, model_materials.glb (each solid in its main material), model_painted.glb
(the model's surface cut fine and coloured patch by patch, to show what the features add) and a sheet of each.
"""
import argparse
import json
from pathlib import Path

import numpy as np
import trimesh
from scipy import sparse
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree
from skimage.color import rgb2lab

from template_fit import load_mesh, render_sheet

SHOWS_M = 0.05                      # a point of the model shows if the skin is this near
CELL_M = 0.05                       # the model's surface is cut to faces about this size for the lookup
MIN_FEATURE_M2 = 0.03
SHADES = {"paint": (128, 133, 138), "dark": (38, 45, 51), "trim": (214, 140, 50), "dark_warm": (70, 52, 36)}


def material_of(rgb: np.ndarray) -> str:
    """A colour group's material, from its average colour: warm and mid-light is trim, dark is dark (warm or not)."""
    light, _, warm = rgb2lab(np.array(rgb, float)[None, None] / 255.0)[0, 0]
    if light < 24:
        return "dark_warm" if warm > 4 else "dark"
    return "trim" if warm > 15 else "paint"


def patches(mesh: trimesh.Trimesh, mask: np.ndarray) -> list[np.ndarray]:
    """Connected sets of the masked faces."""
    adj = mesh.face_adjacency[mask[mesh.face_adjacency].all(1)]
    n = len(mesh.faces)
    _, lab = connected_components(sparse.coo_matrix((np.ones(len(adj)), (adj[:, 0], adj[:, 1])), shape=(n, n)), directed=False)
    return [np.flatnonzero((lab == l) & mask) for l in np.unique(lab[mask])]


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("template"); ap.add_argument("regions"); ap.add_argument("scripted"); ap.add_argument("out")
    ap.add_argument("--extra", nargs="*", default=[]); ap.add_argument("--no-render", action="store_true")
    args = ap.parse_args()
    regions, scripted, out = Path(args.regions), Path(args.scripted), Path(args.out); out.mkdir(parents=True, exist_ok=True)
    skin = load_mesh(Path(args.template) / "skin.glb")
    groups = json.loads((regions / "regions.json").read_text())["groups"]
    names = sorted(SHADES)
    group_mat = np.array([names.index(material_of([int(g["colour"][i:i + 2], 16) for i in (1, 3, 5)])) for g in groups])
    skin_mat = group_mat[np.load(regions / "skin_labels.npz")["group"]]
    tree = cKDTree(skin.vertices)

    solids: list[tuple[str, str, trimesh.Trimesh]] = []          # part, solid, mesh
    for report in sorted((json.loads(p.read_text()) for p in scripted.glob("*.json")), key=lambda r: -r["lump_m3"]):
        for name, mesh in trimesh.load(scripted / f"{report['part']}.glb", force="scene").geometry.items():
            solids.append((report["part"], name, mesh))
            if report["mirror"]:
                twin = mesh.copy(); twin.vertices[:, 0] *= -1; twin.invert(); solids.append((report["part"], name + "_port", twin))
    for extra in args.extra:
        for name, mesh in trimesh.load(extra, force="scene").geometry.items():
            solids.append((Path(extra).stem, name, mesh))

    flat, painted, rows, used = trimesh.Scene(), trimesh.Scene(), [], np.zeros(len(skin.vertices), bool)
    for part, name, mesh in solids:
        fine = trimesh.Trimesh(*trimesh.remesh.subdivide_to_size(mesh.vertices, mesh.faces, CELL_M), process=False)
        fine.merge_vertices()
        gap, near = tree.query(fine.triangles_center)
        shows, mat, area = gap < SHOWS_M, skin_mat[near], fine.area_faces
        used[near[shows]] = True
        share = np.array([area[shows & (mat == m)].sum() for m in range(len(names))])
        main_mat = int(share.argmax()) if share.sum() > 0 else names.index("paint")
        features = []
        for m in range(len(names)):
            if m == main_mat:
                continue
            for faces in patches(fine, shows & (mat == m)):
                a = float(area[faces].sum())
                if a >= MIN_FEATURE_M2:
                    pts = fine.triangles_center[faces]
                    features.append({"material": names[m], "area_m2": round(a, 3), "centre_m": np.round(pts.mean(0), 2).tolist(),
                                     "size_m": np.round(np.ptp(pts, axis=0), 2).tolist()})
        features.sort(key=lambda f: -f["area_m2"])
        rows.append({"part": part, "solid": name, "triangles": int(len(mesh.faces)), "showing_m2": round(float(area[shows].sum()), 2),
                     "showing_share": round(float(area[shows].sum() / area.sum()), 2), "material": names[main_mat],
                     "purity": round(float(share[main_mat] / max(share.sum(), 1e-9)), 2),
                     "shares": {names[m]: round(float(share[m] / max(share.sum(), 1e-9)), 2) for m in range(len(names)) if share[m] > 0},
                     "features": features})
        c = mesh.copy(); c.visual = trimesh.visual.ColorVisuals(c, face_colors=[*SHADES[names[main_mat]], 255]); flat.add_geometry(c, node_name=name, geom_name=name)
        # Painted: a face takes the skin's material where the skin is near, else the solid's main material. Lone faces are noise.
        look = np.where(gap < 3 * SHOWS_M, mat, main_mat)
        for m in range(len(names)):
            for faces in patches(fine, look == m):
                if m != main_mat and area[faces].sum() < MIN_FEATURE_M2:
                    look[faces] = main_mat
        fine.visual = trimesh.visual.ColorVisuals(fine, face_colors=np.c_[np.array([SHADES[n] for n in names])[look], np.full(len(look), 255)])
        painted.add_geometry(fine, node_name=name, geom_name=name)

    vert_area = np.zeros(len(skin.vertices)); np.add.at(vert_area, skin.faces.ravel(), np.repeat(skin.area_faces / 3, 3))
    reach, _ = cKDTree(np.vstack([trimesh.sample.sample_surface(m, max(2000, int(m.area * 4000)), seed=1)[0] for _, _, m in solids])).query(skin.vertices)
    far = reach > SHOWS_M
    summary = {"group_materials": {g["colour"]: names[group_mat[i]] for i, g in enumerate(groups)},
               "skin_share_by_material": {n: round(float(vert_area[skin_mat == i].sum() / vert_area.sum()), 3) for i, n in enumerate(names)},
               "skin_not_on_any_solid": {"share": round(float(vert_area[far].sum() / vert_area.sum()), 3),
                                         "by_material": {n: round(float(vert_area[far & (skin_mat == i)].sum() / max(vert_area[far].sum(), 1e-9)), 2) for i, n in enumerate(names)}},
               "solids": rows}
    (out / "materials.json").write_text(json.dumps(summary, indent=1) + "\n")
    lines = ["| Part | Solid | Material | Purity | Other materials | Features over %.2f m2 |" % MIN_FEATURE_M2, "| --- | --- | --- | --- | --- | --- |"]
    for r in rows:
        if r["solid"].endswith("_port"):
            continue
        other = ", ".join(f"{k} {v:.0%}" for k, v in r["shares"].items() if k != r["material"] and v >= 0.03)
        feats = "; ".join(f"{f['material']} {f['area_m2']:.2f}" for f in r["features"][:5]) + (f" (+{len(r['features']) - 5})" if len(r["features"]) > 5 else "")
        lines.append(f"| {r['part']} | {r['solid']} | {r['material']} | {r['purity']:.0%} | {other} | {feats} |")
    (out / "materials.md").write_text("\n".join(lines) + "\n")
    flat.export(out / "model_materials.glb"); painted.export(out / "model_painted.glb")
    if not args.no_render:
        render_sheet(out / "model_materials.glb", out / "sheet_model_materials.png", "Scripted model, one material per solid (from the colour groups)", None)
        render_sheet(out / "model_painted.glb", out / "sheet_model_painted.png", "Scripted model with the colour features painted on", None)
    print(json.dumps({k: v for k, v in summary.items() if k != "solids"}, indent=1)); print("\n".join(lines))


if __name__ == "__main__":
    main()
