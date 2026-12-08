# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "scikit-image", "trimesh", "pillow"]
# ///
"""Template fit: score a scripted model against an image-to-3D mesh used as a template (#2262).

    uv run template_fit.py template <raw.glb> <template_dir>      build the template (align, fill solid, mirror)
                                    [--length 8 | --height 1.95] [--pitch 0.02] [--pad 0.6] [--bow-plus-z] [--keep starboard|port]
    uv run template_fit.py flatten <scene.tscn> <out.glb>         one GLB from a Godot scene of GLB instances
    uv run template_fit.py score <template_dir> <candidate.glb> <out_dir> [--align]
    uv run template_fit.py sheet <any.glb> <sheet.png> [--title ...]   eight views of a GLB

Frame: the scout's (bow -Z, +X starboard, Y up, metres). Both shapes are compared as filled solids on one voxel grid
and as the outer skins of those solids, so interiors and wall thickness do not count.
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
from pathlib import Path

import numpy as np
import trimesh
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as ndi
from scipy.spatial import cKDTree
from skimage import measure

PITCH = 0.02          # default voxel size, metres (template --pitch)
SEAL_LIGHT = 2        # voxels: closes cracks before the outside is flooded
SEAL_ENVELOPE = 6     # voxels (12 cm): closes the larger openings, only to find the interior
CORE_DEPTH = 8        # voxels: how far inside the sealed envelope the interior fill starts
CLAMP_M = 0.25        # heat maps saturate at this deviation
VIEWS = [("a", 0, 10), ("b", 90, 10), ("c", 180, 10), ("d", 270, 10), ("e", 45, 25), ("f", 225, 25), ("g", 0, 89), ("h", 135, -20)]
REPO = Path(__file__).resolve().parents[2]


class Grid:
    def __init__(self, origin: np.ndarray, shape: np.ndarray, pitch: float) -> None:
        self.origin, self.shape, self.pitch = np.asarray(origin, float), np.asarray(shape, int), float(pitch)

    def index(self, pts: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        idx = np.floor((pts - self.origin) / self.pitch).astype(int)
        ok = np.all((idx >= 0) & (idx < self.shape), axis=1)
        return idx, ok

    def occupancy(self, mesh: trimesh.Trimesh, min_count: float = 2e6) -> tuple[np.ndarray, float]:
        """Surface voxels of a mesh, and the share of its surface that fell outside the grid."""
        count = int(min(4e7, max(min_count, mesh.area / self.pitch ** 2 * 12)))
        pts, _ = trimesh.sample.sample_surface(mesh, count)
        idx, ok = self.index(np.asarray(pts))
        occ = np.zeros(self.shape, bool)
        occ[tuple(idx[ok].T)] = True
        return occ, float(1 - ok.mean())

    def lookup(self, vol: np.ndarray, pts: np.ndarray) -> np.ndarray:
        idx, ok = self.index(pts)
        out = np.zeros(len(pts), bool)
        out[ok] = vol[tuple(idx[ok].T)]
        return out


def fill_solid(occ: np.ndarray) -> np.ndarray:
    """The solid a surface encloses: outside is whatever the grid's corner can reach; openings up to the envelope
    seal are plugged so a hollow, leaky shell still fills."""
    def outside(seal: int) -> np.ndarray:
        lab, _ = ndi.label(~ndi.binary_dilation(occ, iterations=seal))
        return ndi.binary_dilation(lab == lab[0, 0, 0], iterations=seal)
    light = ~outside(SEAL_LIGHT) | occ
    envelope = ~outside(SEAL_ENVELOPE) | occ
    core = ndi.binary_erosion(envelope, iterations=CORE_DEPTH)
    inside = ndi.binary_propagation(core, mask=envelope & ~ndi.binary_dilation(occ, iterations=1))
    return light | (ndi.binary_dilation(inside, iterations=1) & envelope)


def skin(solid: np.ndarray, grid: Grid) -> trimesh.Trimesh:
    """The solid's outer surface (smoothed marching cubes)."""
    field = ndi.distance_transform_edt(solid) - ndi.distance_transform_edt(~solid)
    field = ndi.gaussian_filter(field.astype(np.float32), 0.7)
    verts, faces, _, _ = measure.marching_cubes(field, 0.0)
    return trimesh.Trimesh(grid.origin + (verts + 0.5) * grid.pitch, faces[:, ::-1], process=False)


def load_mesh(path: Path) -> trimesh.Trimesh:
    return trimesh.load(path, force="mesh", process=False)


# ---- template

def cmd_template(args: argparse.Namespace) -> None:
    """Align a raw image-to-3D mesh to the scout frame, fill it solid and mirror the starboard half onto port."""
    out = Path(args.out); out.mkdir(parents=True, exist_ok=True)
    raw = load_mesh(Path(args.raw))
    lo, hi = raw.vertices.min(0), raw.vertices.max(0)
    centre, scale = (lo + hi) / 2, args.length / (hi[2] - lo[2])
    if args.height:                                                         # a standing figure: scaled by height, feet on Y = 0
        centre, scale = np.array([centre[0], lo[1], centre[2]]), args.height / (hi[1] - lo[1])
    sign = np.array([-1.0, 1.0, -1.0]) if args.bow_plus_z else np.ones(3)   # half-turn about Y puts the bow at -Z
    raw.vertices = (raw.vertices - centre) * scale * sign
    pitch = args.pitch
    half = np.abs(raw.vertices).max(0) + args.pad
    shape = (np.ceil(2 * half / pitch).astype(int) // 2) * 2                # even: x = 0 lies between two voxels
    grid = Grid(-shape * pitch / 2, shape, pitch)
    occ, _ = grid.occupancy(raw)
    solid = fill_solid(occ)
    h = shape[0] // 2
    keep = solid[h:] if args.keep == "starboard" else solid[:h][::-1]
    solid = np.concatenate([keep[::-1], keep], axis=0)
    np.savez_compressed(out / "solid.npz", solid=solid, origin=grid.origin, shape=grid.shape, pitch=pitch)
    mesh = skin(solid, grid); mesh.export(out / "skin.glb")
    info = {"source": str(args.raw), "centre": centre.tolist(), "scale": float(scale), "bow_plus_z": bool(args.bow_plus_z), "kept_side": args.keep,
            "pitch_m": pitch, "grid": shape.tolist(), "volume_m3": round(float(solid.sum() * pitch ** 3), 4),
            "skin_triangles": len(mesh.faces), "bounds_m": np.round(mesh.bounds, 3).tolist()}
    (out / "template.json").write_text(json.dumps(info, indent=2) + "\n")
    print(json.dumps(info, indent=2))


def load_template(folder: Path) -> tuple[np.ndarray, Grid, trimesh.Trimesh]:
    z = np.load(folder / "solid.npz")
    return z["solid"], Grid(z["origin"], z["shape"], float(z["pitch"])), load_mesh(folder / "skin.glb")


# ---- flatten a Godot scene

def _xform(text: str | None) -> np.ndarray:
    m = np.eye(4)
    if text:
        v = [float(x) for x in text.split(",")]
        m[:3, :3], m[:3, 3] = np.array(v[:9]).reshape(3, 3), v[9:]
    return m


def _collect(tscn: Path, world: np.ndarray, prefix: str, out: dict[str, trimesh.Trimesh]) -> None:
    text = tscn.read_text()
    res = {}
    for line in re.findall(r"\[ext_resource [^\]]*\]", text):
        p, i = re.search(r'path="res://([^"]+)"', line), re.search(r' id="([^"]+)"', line)
        if p and i:
            res[i.group(1)] = REPO / p.group(1)
    paths: dict[str, np.ndarray] = {}
    for head, body in re.findall(r"\[node ([^\]]*)\]([^\[]*)", text):
        name = re.search(r'name="([^"]+)"', head).group(1)
        parent = re.search(r'parent="([^"]+)"', head)
        t = re.search(r"^transform = Transform3D\(([^)]*)\)", body, re.M)
        if not parent:
            path, base = ".", world
        else:
            path = name if parent.group(1) == "." else f"{parent.group(1)}/{name}"
            base = paths.get(parent.group(1), world)
        m = base @ _xform(t.group(1) if t else None)
        paths[path] = m
        inst = re.search(r'instance=ExtResource\("([^"]+)"\)', head)
        if not inst or inst.group(1) not in res:
            continue
        target, label = res[inst.group(1)], prefix + path
        if target.suffix == ".tscn":
            _collect(target, m, label + "/", out)
        elif target.suffix == ".glb":
            mesh = load_mesh(target); mesh.apply_transform(m); out[label] = mesh


def cmd_flatten(args: argparse.Namespace) -> None:
    parts: dict[str, trimesh.Trimesh] = {}
    _collect(Path(args.scene).resolve(), np.eye(4), "", parts)
    scene = trimesh.Scene()
    for name, mesh in parts.items():
        scene.add_geometry(mesh, node_name=name, geom_name=name)
    scene.export(args.out)
    tris = {k: len(v.faces) for k, v in parts.items()}
    print(json.dumps({"parts": tris, "triangles": sum(tris.values()), "bounds_m": np.round(scene.bounds, 3).tolist()}, indent=2))


# ---- score

def fit_scale_translation(src: np.ndarray, dst: np.ndarray, rounds: int = 40, keep: float = 0.7) -> tuple[float, np.ndarray]:
    """Uniform scale and translation (no rotation) that best lays src points on dst points, ignoring the worst-matched
    share each round so parts that only one shape has do not drag the fit."""
    tree = cKDTree(dst); s, t = 1.0, np.zeros(3)
    for _ in range(rounds):
        cur = src * s + t
        d, j = tree.query(cur)
        sel = d <= np.quantile(d, keep)
        p, q = src[sel], dst[j[sel]]
        pm, qm = p.mean(0), q.mean(0)
        s = float(((q - qm) * (p - pm)).sum() / ((p - pm) ** 2).sum())
        t = qm - s * pm
    return s, t


def distances(pts: np.ndarray, other: trimesh.Trimesh, other_solid: np.ndarray, grid: Grid, n: int = 2_000_000) -> np.ndarray:
    """Signed distance from points to another skin: positive where the point lies outside the other solid."""
    cloud, _ = trimesh.sample.sample_surface(other, n)
    d, _ = cKDTree(np.asarray(cloud)).query(pts)
    return np.where(grid.lookup(other_solid, pts), -d, d)


def stats(d: np.ndarray) -> dict:
    a = np.abs(d)
    return {"mean_cm": round(float(a.mean() * 100), 2), "median_cm": round(float(np.median(a) * 100), 2),
            "p90_cm": round(float(np.quantile(a, 0.9) * 100), 2), "p99_cm": round(float(np.quantile(a, 0.99) * 100), 2),
            "within_2cm": round(float((a < 0.02).mean()), 3), "within_5cm": round(float((a < 0.05).mean()), 3),
            "within_10cm": round(float((a < 0.10).mean()), 3)}


def lumps(vol: np.ndarray, grid: Grid, top: int = 12, min_m3: float = 0.002) -> list[dict]:
    """Separate pieces of a difference volume, largest first. A one-voxel opening drops skin-thin slivers."""
    lab, k = ndi.label(ndi.binary_opening(vol, iterations=1))
    if not k:
        return []
    sizes = ndi.sum(np.ones_like(lab, bool), lab, range(1, k + 1)) * grid.pitch ** 3
    boxes = ndi.find_objects(lab)
    out = []
    for i in np.argsort(sizes)[::-1][:top]:
        if sizes[i] < min_m3:
            break
        lo = grid.origin + np.array([s.start for s in boxes[i]]) * grid.pitch
        hi = grid.origin + np.array([s.stop for s in boxes[i]]) * grid.pitch
        out.append({"volume_m3": round(float(sizes[i]), 3), "centre_m": np.round((lo + hi) / 2, 2).tolist(),
                    "size_m": np.round(hi - lo, 2).tolist()})
    return out


def ramp(d: np.ndarray) -> np.ndarray:
    """Diverging colours: blue inside the other shape, pale grey on it, red outside it."""
    t = np.clip(d / CLAMP_M, -1, 1)[:, None]
    mid, blue, red = np.array([225, 225, 220.0]), np.array([33, 84, 166.0]), np.array([178, 34, 34.0])
    rgb = np.where(t < 0, mid + (blue - mid) * -t, mid + (red - mid) * t)
    return np.c_[rgb, np.full(len(d), 255)].astype(np.uint8)


def render_sheet(glb: Path, sheet: Path, title: str, legend: tuple[str, str] | None) -> None:
    viewer = Path(__file__).parent / "viewer"
    if not (viewer / "node_modules" / "three").exists():
        subprocess.run(["npm", "install", "--silent"], cwd=viewer, check=True)
    tmp = sheet.parent / (sheet.stem + "_views"); tmp.mkdir(exist_ok=True)
    spec = json.dumps([[n, az, el] for n, az, el in VIEWS])
    subprocess.run(["node", "shoot.js", str(glb.resolve()), str(tmp.resolve()), spec], cwd=viewer, check=True, capture_output=True)
    cell = (800, 600); img = Image.new("RGB", (cell[0] * 4, 110 + cell[1] * 2), (42, 45, 49))
    for i, (n, _, _) in enumerate(VIEWS):
        img.paste(Image.open(tmp / f"{n}.png").resize(cell), ((i % 4) * cell[0], 110 + (i // 4) * cell[1]))
    draw = ImageDraw.Draw(img)
    try:
        big = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 40)
        small = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 28)
    except OSError:
        big = small = ImageFont.load_default()
    draw.text((30, 12), title, fill=(235, 235, 235), font=big)
    if legend is None:
        img.save(sheet); return
    x0, w = 30, 600
    bar = ramp(np.linspace(-CLAMP_M, CLAMP_M, w))[:, :3]
    img.paste(Image.fromarray(np.repeat(bar[None], 26, axis=0)), (x0, 68))
    cm = int(CLAMP_M * 100)
    draw.text((x0 + w + 20, 66), f"blue: {legend[0]} (to {cm} cm)   grey: match   red: {legend[1]} (to {cm} cm)", fill=(210, 210, 210), font=small)
    img.save(sheet)


def cmd_score(args: argparse.Namespace) -> None:
    out = Path(args.out); out.mkdir(parents=True, exist_ok=True)
    t_solid, grid, t_skin = load_template(Path(args.template))
    cand = load_mesh(Path(args.candidate))
    report: dict = {"template": str(args.template), "candidate": str(args.candidate), "candidate_triangles": len(cand.faces),
                    "pitch_m": grid.pitch}
    if args.align:
        src, _ = trimesh.sample.sample_surface(cand, 200_000); dst, _ = trimesh.sample.sample_surface(t_skin, 400_000)
        s, t = fit_scale_translation(np.asarray(src), np.asarray(dst))
        cand.vertices = cand.vertices * s + t
        report["alignment"] = {"scale": round(s, 4), "translation_m": np.round(t, 3).tolist()}
    occ, lost = grid.occupancy(cand)
    c_solid = fill_solid(occ); c_skin = skin(c_solid, grid)
    v = grid.pitch ** 3
    inter, union = (t_solid & c_solid).sum(), (t_solid | c_solid).sum()
    missing, excess = t_solid & ~c_solid, c_solid & ~t_solid
    report["volume"] = {"overlap_iou": round(float(inter / union), 3), "template_m3": round(float(t_solid.sum() * v), 2),
                        "candidate_m3": round(float(c_solid.sum() * v), 2), "missing_m3": round(float(missing.sum() * v), 2),
                        "excess_m3": round(float(excess.sum() * v), 2), "candidate_surface_outside_grid": round(lost, 4)}
    d_t = distances(t_skin.vertices, c_skin, c_solid, grid)       # template skin against the candidate
    d_c = distances(c_skin.vertices, t_skin, t_solid, grid)       # candidate skin against the template
    report["template_to_candidate"] = stats(d_t)
    report["candidate_to_template"] = stats(d_c)
    report["chamfer_cm"] = round((report["template_to_candidate"]["mean_cm"] + report["candidate_to_template"]["mean_cm"]) / 2, 2)
    report["missing_lumps"] = lumps(missing, grid)
    report["excess_lumps"] = lumps(excess, grid)
    (out / "score.json").write_text(json.dumps(report, indent=2) + "\n")
    t_skin.visual.vertex_colors = ramp(d_t); t_skin.export(out / "template_deviation.glb")
    c_skin.visual.vertex_colors = ramp(d_c); c_skin.export(out / "candidate_deviation.glb")
    if not args.no_render:
        head = f"overlap {report['volume']['overlap_iou']:.0%}, mean gap {report['chamfer_cm']} cm"
        render_sheet(out / "template_deviation.glb", out / "sheet_template_deviation.png",
                     f"Template, coloured by distance to the candidate ({head})", ("candidate covers it", "candidate is missing this"))
        render_sheet(out / "candidate_deviation.glb", out / "sheet_candidate_deviation.png",
                     f"Candidate, coloured by distance to the template ({head})", ("template covers it", "template has nothing here"))
    print(json.dumps(report, indent=2))


def cmd_sheet(args: argparse.Namespace) -> None:
    render_sheet(Path(args.glb), Path(args.out), args.title, None)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    t = sub.add_parser("template"); t.add_argument("raw"); t.add_argument("out")
    t.add_argument("--length", type=float, default=8.0, help="hull length in metres along the mesh's Z")
    t.add_argument("--bow-plus-z", action="store_true", help="the raw mesh has its bow at +Z (turn it to -Z)")
    t.add_argument("--keep", choices=["starboard", "port"], default="starboard", help="the half to mirror onto the other")
    t.add_argument("--pad", type=float, default=0.6, help="empty margin around the template, metres")
    t.add_argument("--height", type=float, default=None, help="for a standing figure: its height in metres along Y, in place of --length; feet go to Y = 0")
    t.add_argument("--pitch", type=float, default=PITCH, help="voxel size, metres; every later step works in voxels, so a small subject wants a small pitch")
    t.set_defaults(fn=cmd_template)
    f = sub.add_parser("flatten"); f.add_argument("scene"); f.add_argument("out"); f.set_defaults(fn=cmd_flatten)
    s = sub.add_parser("score"); s.add_argument("template"); s.add_argument("candidate"); s.add_argument("out")
    s.add_argument("--align", action="store_true", help="first fit the candidate to the template by scale and translation")
    s.add_argument("--no-render", action="store_true"); s.set_defaults(fn=cmd_score)
    h = sub.add_parser("sheet", help="eight views of any GLB"); h.add_argument("glb"); h.add_argument("out")
    h.add_argument("--title", default=""); h.set_defaults(fn=cmd_sheet)
    args = ap.parse_args(); args.fn(args)


if __name__ == "__main__":
    main()
