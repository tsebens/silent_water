# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "scikit-image", "trimesh", "pillow", "networkx"]
# ///
"""Measure the relief the scripted model leaves behind: how far the source surface stands above or below it (#2262).

    uv run relief.py <template_dir> <regions_dir> <scripted_dir> <out_dir> [--extra <part.glb> ...] [--no-render]

The volume scorer works on a 2 cm grid and drops thin leftovers, so anything wide and shallow (a collar, a frame, a
raised strip) is folded into the solid under it. This measures such things directly on the surfaces. It samples the
raw mesh's outer surface on the side the art shows, and for each sample records its height over the nearest scripted
solid (positive is proud of it), which solid that is, and its material from the texture's colour groups.

Writes relief.npz (points, height, solid index, material index, and the name lists), relief.json (per-solid
figures), and skin_relief.glb with a sheet: the template skin coloured by height, blue sunken to red proud,
clamped at CLAMP_M.
"""
import argparse
import json
from pathlib import Path

import numpy as np
import trimesh
from scipy.spatial import cKDTree
from skimage.color import rgb2lab

from materials import SHADES, material_of
from template_fit import CLAMP_M as TEMPLATE_CLAMP_M
from template_fit import load_mesh, ramp, render_sheet

CLAMP_M = 0.06
OUTER_M = 0.03                      # a raw sample counts as outer surface if the template skin is this near
SAMPLES = 3_000_000


def raw_surface(folder: Path, n: int = SAMPLES) -> tuple[np.ndarray, np.ndarray]:
    """Points on the raw mesh in the sub frame, with their texture colour."""
    info = json.loads((folder / "template.json").read_text())
    raw = trimesh.load(info["source"], force="mesh", process=False)
    sign = np.array([-1.0, 1.0, -1.0]) if info.get("bow_plus_z") else np.ones(3)
    pts, face = trimesh.sample.sample_surface(raw, n, seed=5)
    bary = trimesh.triangles.points_to_barycentric(raw.triangles[face], pts)
    uv = (raw.visual.uv[raw.faces[face]] * bary[:, :, None]).sum(1)
    img = np.asarray(raw.visual.material.baseColorTexture.convert("RGB"))
    h, w = img.shape[:2]
    rgb = img[np.clip(((1 - uv[:, 1]) * (h - 1)).round().astype(int), 0, h - 1), np.clip((uv[:, 0] * (w - 1)).round().astype(int), 0, w - 1)]
    return (np.asarray(pts) - np.array(info["centre"])) * info["scale"] * sign, rgb


def load_solids(scripted: Path, extra: list[str]) -> list[tuple[str, trimesh.Trimesh]]:
    """Every solid of the scripted model as (part/solid, mesh), mirrored copies included."""
    out = []
    for report in sorted((json.loads(p.read_text()) for p in scripted.glob("*.json") if "mirror" in json.loads(p.read_text())), key=lambda r: -r.get("lump_m3", 0)):
        for name, mesh in trimesh.load(scripted / f"{report['part']}.glb", force="scene").geometry.items():
            name = name if "/" in name else f"{report['part']}/{name}"
            out.append((name, mesh))
            if report["mirror"]:
                twin = mesh.copy(); twin.vertices[:, 0] *= -1; twin.invert(); out.append((name + "_port", twin))
    for e in extra:
        for name, mesh in trimesh.load(e, force="scene").geometry.items():
            out.append((f"{Path(e).stem}/{name}", mesh))
    return out


class Model:
    """The scripted model as a cloud of surface samples, for signed height lookups."""

    def __init__(self, solids: list[tuple[str, trimesh.Trimesh]]) -> None:
        self.names = [n for n, _ in solids]
        pts, nrm, sid = [], [], []
        for i, (_, m) in enumerate(solids):
            p, f = trimesh.sample.sample_surface(m, max(4000, int(m.area * 12000)), seed=2)
            pts.append(p); nrm.append(m.face_normals[f]); sid.append(np.full(len(p), i))
        self.pts, self.nrm, self.sid = np.vstack(pts), np.vstack(nrm), np.concatenate(sid)
        self.tree = cKDTree(self.pts)

    def height(self, q: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        """Signed height of each point over the nearest solid's surface, and that solid's index."""
        _, i = self.tree.query(q)
        return np.einsum("ij,ij->i", q - self.pts[i], self.nrm[i]), self.sid[i]


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("template"); ap.add_argument("regions"); ap.add_argument("scripted"); ap.add_argument("out")
    ap.add_argument("--extra", nargs="*", default=[]); ap.add_argument("--no-render", action="store_true")
    args = ap.parse_args()
    folder, out = Path(args.template), Path(args.out); out.mkdir(parents=True, exist_ok=True)
    skin = load_mesh(folder / "skin.glb")
    info = json.loads((folder / "template.json").read_text())
    pts, rgb = raw_surface(folder)
    side = pts[:, 0] >= 0 if info["kept_side"] == "starboard" else pts[:, 0] <= 0
    gap, _ = cKDTree(skin.vertices).query(pts)
    keep = side & (gap < OUTER_M)
    pts, rgb = pts[keep], rgb[keep]
    groups = json.loads((Path(args.regions) / "regions.json").read_text())["groups"]
    names = sorted(SHADES)
    centres = np.array([[int(g["colour"][i:i + 2], 16) for i in (1, 3, 5)] for g in groups], float)
    group = cKDTree(rgb2lab(centres[None] / 255.0)[0]).query(rgb2lab(rgb[None] / 255.0)[0])[1]
    mat = np.array([names.index(material_of(c)) for c in centres])[group]
    model = Model(load_solids(Path(args.scripted), args.extra))
    height, solid = model.height(pts)
    np.savez_compressed(out / "relief.npz", points=pts.astype(np.float32), height=height.astype(np.float32), solid=solid.astype(np.int16),
                        material=mat.astype(np.int8), solids=np.array(model.names), materials=np.array(names))
    rows = []
    for i, n in enumerate(model.names):
        m = solid == i
        if m.sum() > 500:
            q = np.quantile(height[m], [0.1, 0.5, 0.9]) * 100
            rows.append({"solid": n, "samples": int(m.sum()), "height_cm": {"p10": round(float(q[0]), 1), "median": round(float(q[1]), 1), "p90": round(float(q[2]), 1)},
                         "share_over_1cm_off": round(float((np.abs(height[m]) > 0.01).mean()), 2)})
    (out / "relief.json").write_text(json.dumps(rows, indent=1) + "\n")
    h, _ = model.height(skin.vertices)
    shaded = skin.copy(); shaded.visual.vertex_colors = ramp(h / CLAMP_M * TEMPLATE_CLAMP_M)
    shaded.export(out / "skin_relief.glb")
    if not args.no_render:
        cm = CLAMP_M * 100
        render_sheet(out / "skin_relief.glb", out / "sheet_skin_relief.png",
                     f"Relief left behind (blue: sunken to {cm:.0f} cm, grey: on the model, red: proud to {cm:.0f} cm)", None)
    print(json.dumps(rows, indent=1))


if __name__ == "__main__":
    main()
