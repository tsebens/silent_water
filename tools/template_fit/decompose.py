# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "scikit-image", "trimesh", "pillow", "shapely", "mapbox-earcut", "manifold3d", "networkx"]
# ///
"""Rebuild a template from simple scripted shapes, bottom up (#2262).

    uv run decompose.py <template_dir> <out_dir> [--depth 3]

Fit one shape to the whole template, subtract it, and treat each leftover lump as a child part: fit, subtract, recurse.
Where a shape overshoots the template, a cut is fitted the same way. Two shape families, tried along X, Y and Z:
  loft     sections along an axis; each section is a superellipse with its own top and bottom half
  extrude  the lump's silhouette along an axis, pushed through its main run
Writes recipe.json (the part tree and every parameter), model.glb (one node per part) and parts_coloured.glb.
The template is symmetric, so an off-centre lump is fitted once on starboard and mirrored to port.
"""
from __future__ import annotations

import argparse
import json
from math import gamma
from pathlib import Path

import numpy as np
import trimesh
from scipy import ndimage as ndi
from shapely.geometry import Polygon
from skimage import measure

from template_fit import Grid, load_template, skin

AX = "xyz"
PAD = 3
OPEN_BY_DEPTH = [3, 2, 1, 1]              # voxels: leftovers thinner than about twice this are skin, not parts
MIN_M3_BY_DEPTH = [0.006, 0.003, 0.0015, 0.001]
MAX_CHILDREN = 14
_N = np.linspace(0.6, 10.0, 400)
_G = np.array([gamma(1 + 1 / n) ** 2 / gamma(1 + 2 / n) for n in _N])   # superellipse area / bounding box area


def exponent(fill: float) -> float:
    return float(np.interp(np.clip(fill, _G[0], _G[-1]), _G, _N))


def main_run(ok: np.ndarray) -> tuple[int, int]:
    """The longest run of True, as [start, stop)."""
    best, start = (0, 0), None
    for i, v in enumerate(list(ok) + [False]):
        if v and start is None:
            start = i
        elif not v and start is not None:
            if i - start > best[1] - best[0]:
                best = (start, i)
            start = None
    return best


def extent(profile: np.ndarray, level: float) -> tuple[int, int]:
    idx = np.nonzero(profile > level * profile.max())[0]
    return int(idx[0]), int(idx[-1]) + 1


def simplify(rows: np.ndarray, tol: np.ndarray) -> list[int]:
    """Indices of the rows to keep so linear interpolation stays within tol (Ramer-Douglas-Peucker on a table)."""
    keep, stack = {0, len(rows) - 1}, [(0, len(rows) - 1)]
    while stack:
        a, b = stack.pop()
        if b - a < 2:
            continue
        t = (np.arange(a + 1, b) - a)[:, None] / (b - a)
        err = (np.abs(rows[a + 1:b] - (rows[a] + (rows[b] - rows[a]) * t)) / tol).max(1)
        i = int(np.argmax(err))
        if err[i] > 1:
            keep.add(a + 1 + i); stack += [(a, a + 1 + i), (a + 1 + i, b)]
    return sorted(keep)


# ---- loft: superellipse sections along an axis. Section columns: k, cu, vs, a, b_top, b_bot, n_top, n_bot (voxels).

def fit_loft(vol: np.ndarray, axis: int, robust: bool) -> dict | None:
    v = np.moveaxis(vol, axis, 0)
    areas = v.reshape(len(v), -1).sum(1)
    k0, k1 = main_run(areas >= max(4, 0.02 * areas.max()))
    if k1 - k0 < 2:
        return None
    rows = []
    for k in range(k0, k1):
        s = v[k]
        u0, u1 = extent(s.sum(1), 0.25 if robust else 0.0)
        v0, v1 = extent(s.sum(0), 0.25 if robust else 0.0)
        s = s[u0:u1, v0:v1]
        width = s.sum(0)
        vs = v0 + float(np.mean(np.nonzero(width >= 0.95 * width.max())[0])) + 0.5
        vs = min(max(vs, v0 + 0.5), v1 - 0.5)
        a, bt, bb = (u1 - u0) / 2, v1 - vs, vs - v0
        split = int(round(vs - v0))
        nt = exponent(s[:, split:].sum() / max(2 * a * bt, 1e-6))
        nb = exponent(s[:, :split].sum() / max(2 * a * bb, 1e-6))
        rows.append([k + 0.5, (u0 + u1) / 2, vs, a, bt, bb, nt, nb])
    rows = np.array(rows)
    if len(rows) >= 5:
        rows[:, 1:] = ndi.median_filter(rows[:, 1:], size=(5, 1), mode="nearest")
    keep = simplify(rows, np.array([1e9, 0.8, 1.2, 0.8, 0.8, 0.8, 0.8, 0.8]))
    st = rows[keep].copy()
    st[0, 0], st[-1, 0] = k0, k1                      # flat caps at the ends of the run
    return {"family": "loft", "axis": axis, "stations": st}


def raster_loft(shape: tuple, p: dict) -> np.ndarray:
    axis, st = p["axis"], p["stations"]
    rest = [s for i, s in enumerate(shape) if i != axis]
    out = np.zeros((shape[axis], *rest), bool)
    uu, vv = np.meshgrid(np.arange(rest[0]) + 0.5, np.arange(rest[1]) + 0.5, indexing="ij")
    for k in range(max(0, int(np.floor(st[0, 0]))), min(shape[axis], int(np.ceil(st[-1, 0])))):
        _, cu, vs, a, bt, bb, nt, nb = [np.interp(k + 0.5, st[:, 0], st[:, i]) for i in range(8)]
        top = vv >= vs
        b, n = np.where(top, bt, bb), np.where(top, nt, nb)
        out[k] = np.abs((uu - cu) / max(a, 1e-6)) ** n + np.abs((vv - vs) / np.maximum(b, 1e-6)) ** n <= 1
    return np.moveaxis(out, 0, axis)


def mesh_loft(p: dict) -> trimesh.Trimesh:
    st = p["stations"]
    m = int(np.clip(2 * np.pi * np.median(st[:, 3]) / 2.5, 12, 48) // 4 * 4)
    th = (np.arange(m) + 0.5) / m * 2 * np.pi
    c, s = np.cos(th), np.sin(th)
    rings = []
    for k, cu, vs, a, bt, bb, nt, nb in st:
        b, n = np.where(s >= 0, bt, bb), np.where(s >= 0, nt, nb)
        rings.append(np.c_[np.full(m, k), cu + a * np.sign(c) * np.abs(c) ** (2 / n), vs + b * np.sign(s) * np.abs(s) ** (2 / n)])
    verts = np.vstack(rings + [[st[0, 0], st[0, 1], st[0, 2]], [st[-1, 0], st[-1, 1], st[-1, 2]]])
    faces = []
    for r in range(len(st) - 1):
        for i in range(m):
            a0, a1, b0, b1 = r * m + i, r * m + (i + 1) % m, (r + 1) * m + i, (r + 1) * m + (i + 1) % m
            faces += [[a0, a1, b1], [a0, b1, b0]]
    c0, c1, last = len(st) * m, len(st) * m + 1, (len(st) - 1) * m
    for i in range(m):
        faces += [[c0, (i + 1) % m, i], [c1, last + i, last + (i + 1) % m]]
    return trimesh.Trimesh(verts, np.array(faces), process=False)


# ---- extrude: a silhouette through the lump's main run

def fit_extrude(vol: np.ndarray, axis: int) -> dict | None:
    v = np.moveaxis(vol, axis, 0)
    areas = v.reshape(len(v), -1).sum(1)
    k0, k1 = main_run(areas >= 0.3 * areas.max())
    if k1 - k0 < 2:
        return None
    mask = v[k0:k1].sum(0) >= 0.5 * (k1 - k0)
    polys = []
    for loop in measure.find_contours(np.pad(mask, 1).astype(float), 0.5):
        poly = Polygon(loop - 0.5).buffer(0).simplify(0.6)        # contour of the padded mask, back to voxel edges
        if not poly.is_empty and poly.geom_type == "Polygon" and poly.area >= 4:
            polys.append(poly)
    if not polys:
        return None
    polys.sort(key=lambda q: -q.area)
    outer = polys[0]
    holes = [q for q in polys[1:] if outer.contains(q) and q.area >= 6]
    shape = Polygon(outer.exterior.coords, [h.exterior.coords for h in holes]).buffer(0)
    if shape.geom_type != "Polygon":
        return None
    return {"family": "extrude", "axis": axis, "k0": k0, "k1": k1, "polygon": shape, "mask": mask}


def raster_extrude(shape: tuple, p: dict) -> np.ndarray:
    axis = p["axis"]
    out = np.zeros((shape[axis], *[s for i, s in enumerate(shape) if i != axis]), bool)
    out[p["k0"]:p["k1"]] = p["mask"]
    return np.moveaxis(out, 0, axis)


def mesh_extrude(p: dict) -> trimesh.Trimesh:
    m = trimesh.creation.extrude_polygon(p["polygon"], p["k1"] - p["k0"])
    return trimesh.Trimesh(np.c_[m.vertices[:, 2] + p["k0"], m.vertices[:, 0], m.vertices[:, 1]], m.faces, process=False)


RASTER = {"loft": raster_loft, "extrude": raster_extrude}
MESH = {"loft": mesh_loft, "extrude": mesh_extrude}


def best_shape(vol: np.ndarray, robust: bool) -> tuple[dict, np.ndarray, float] | None:
    """The family and axis with the best overlap; a loft wins a near tie because it is the simpler recipe."""
    best = None
    for axis in range(3):
        for p in (fit_loft(vol, axis, robust), fit_extrude(vol, axis)):
            if p is None:
                continue
            solid = RASTER[p["family"]](vol.shape, p)
            iou = (solid & vol).sum() / max((solid | vol).sum(), 1) + (0.03 if p["family"] == "loft" else 0.0)
            if best is None or iou > best[2]:
                best = (p, solid, iou)
    return best


def lumps(vol: np.ndarray, opening: int, min_voxels: float) -> list[np.ndarray]:
    """Separate lumps of a leftover volume, largest first, each grown back to its full extent inside the leftover."""
    lab, k = ndi.label(ndi.binary_opening(vol, iterations=opening))
    if not k:
        return []
    sizes = np.bincount(lab.ravel())[1:]
    out = []
    for i in np.argsort(sizes)[::-1][:MAX_CHILDREN * 2]:
        if sizes[i] < min_voxels:
            break
        out.append(ndi.binary_dilation(lab == i + 1, iterations=opening + 1) & vol)
    return out


class Builder:
    def __init__(self, template: np.ndarray, grid: Grid, depth: int) -> None:
        self.t, self.grid, self.depth, self.count = template, grid, depth, 0
        self.mid = template.shape[0] / 2

    def crop(self, mask: np.ndarray, base: tuple) -> tuple[np.ndarray, tuple]:
        """A lump cut down to its padded bounding box. `base` is the lump array's own offset in the full grid."""
        box = ndi.find_objects(mask.astype(np.uint8))[0]
        lo = [max(0, s.start + b - PAD) for s, b in zip(box, base)]
        hi = [min(n, s.stop + b + PAD) for s, b, n in zip(box, base, self.t.shape)]
        out = np.zeros([h - l for l, h in zip(lo, hi)], bool)
        src = tuple(slice(l - b, h - b) for l, h, b in zip(lo, hi, base))
        clip = tuple(slice(max(0, s.start), min(n, s.stop)) for s, n in zip(src, mask.shape))
        dst = tuple(slice(c.start - s.start, c.stop - s.start) for c, s in zip(clip, src))
        out[dst] = mask[clip]
        return out, tuple(lo)

    def fit(self, vol: np.ndarray, base: tuple, depth: int, name: str, recurse: bool = True) -> dict | None:
        found = best_shape(vol, robust=recurse and depth == 0)
        if found is None:
            return None
        p, solid, _ = found
        v = self.grid.pitch ** 3
        min_vox = MIN_M3_BY_DEPTH[min(depth, 3)] / v
        opening = OPEN_BY_DEPTH[min(depth, 3)]
        if recurse and depth == 0:
            # Refit the body on the template without its lumps, so pods and fins do not fatten the sections.
            for _ in range(3):
                for lump in lumps(vol & ~solid, opening, min_vox):
                    vol = vol & ~ndi.binary_dilation(lump, iterations=2)
                p, solid, _ = best_shape(vol, robust=True)
            vol = self.t[tuple(slice(b, b + n) for b, n in zip(base, vol.shape))]
        self.count += 1
        tloc = self.t[tuple(slice(b, b + n) for b, n in zip(base, vol.shape))]
        node = {"name": name, "shape": p, "base": base, "children": [], "cuts": [], "lump": vol,
                "explains": round(float((solid & vol).sum() / max(vol.sum(), 1)), 3)}
        if not recurse:
            return node
        for i, lump in enumerate(lumps(solid & ~tloc, max(1, opening - 1), min_vox)[:6]):
            sub, sbase = self.crop(lump, base)
            cut = self.fit(sub, sbase, depth, f"{name}_cut{i}", recurse=False)
            if cut:
                node["cuts"].append(cut)
        if depth + 1 <= self.depth:
            i = 0
            for lump in lumps(vol & ~solid, opening, min_vox):
                cx = base[0] + np.nonzero(lump)[0].mean()
                if cx < self.mid - 1.5:
                    continue                                   # the port twin of a starboard lump
                sub, sbase = self.crop(lump, base)
                child = self.fit(sub, sbase, depth + 1, f"{name}_{i}")
                if child:
                    child["mirror"] = bool(cx > self.mid + 1.5)
                    node["children"].append(child); i += 1
                if i >= MAX_CHILDREN:
                    break
        return node

    # ---- output

    def world(self, p: dict, base: tuple) -> trimesh.Trimesh:
        m = MESH[p["family"]](p)
        order = [p["axis"]] + [i for i in range(3) if i != p["axis"]]     # mesh columns are (k, u, v)
        xyz = np.zeros_like(m.vertices)
        for col, ax in enumerate(order):
            xyz[:, ax] = self.grid.origin[ax] + (m.vertices[:, col] + base[ax]) * self.grid.pitch
        out = trimesh.Trimesh(xyz, m.faces, process=True)
        out.fix_normals()
        return out

    def part_mesh(self, node: dict) -> trimesh.Trimesh:
        mesh = self.world(node["shape"], node["base"])
        cuts = [self.world(c["shape"], c["base"]) for c in node["cuts"]]
        if cuts:
            try:
                done = trimesh.boolean.difference([mesh, *cuts], engine="manifold")
                if len(done.faces):
                    mesh = done
            except Exception as e:                              # a cut that will not boolean is skipped, and said so
                node["cut_error"] = str(e)[:120]
        return mesh

    def emit(self, node: dict, out: dict, mirror: bool = False) -> None:
        mesh = self.part_mesh(node)
        mirror = mirror or node.get("mirror", False)
        out[node["name"]] = mesh
        if mirror:
            twin = mesh.copy(); twin.vertices[:, 0] *= -1; twin.invert(); out[node["name"] + "_port"] = twin
        node["triangles"] = len(mesh.faces)
        for c in node["children"]:
            self.emit(c, out, mirror)

    def describe(self, node: dict) -> dict:
        p, base, g = node["shape"], node["base"], self.grid
        order = [p["axis"]] + [i for i in range(3) if i != p["axis"]]
        d = {"name": node["name"], "family": p["family"], "axis": AX[p["axis"]], "mirrored_to_port": node.get("mirror", False),
             "explains_share_of_lump": node["explains"], "triangles": node.get("triangles")}
        def metres(col: int, vals: np.ndarray) -> np.ndarray:
            return g.origin[order[col]] + (vals + base[order[col]]) * g.pitch
        if p["family"] == "loft":
            st = p["stations"]
            d["section_axes"] = [AX[order[1]], AX[order[2]]]
            d["stations"] = [{"at_m": round(float(metres(0, s[0])), 3), "centre_m": [round(float(metres(1, s[1])), 3), round(float(metres(2, s[2])), 3)],
                              "half_width_m": round(float(s[3] * g.pitch), 3), "up_m": round(float(s[4] * g.pitch), 3),
                              "down_m": round(float(s[5] * g.pitch), 3), "exponent_up": round(float(s[6]), 2),
                              "exponent_down": round(float(s[7]), 2)} for s in st]
        else:
            xy = np.array(p["polygon"].exterior.coords)
            d["from_m"], d["to_m"] = round(float(metres(0, p["k0"])), 3), round(float(metres(0, p["k1"])), 3)
            d["outline_axes"] = [AX[order[1]], AX[order[2]]]
            d["outline_m"] = np.round(np.c_[metres(1, xy[:, 0]), metres(2, xy[:, 1])], 3).tolist()
            d["holes"] = len(p["polygon"].interiors)
        if node.get("cut_error"):
            d["cut_error"] = node["cut_error"]
        d["cuts"] = [self.describe(c) for c in node["cuts"]]
        d["children"] = [self.describe(c) for c in node["children"]]
        return d


PALETTE = [(140, 146, 153), (230, 159, 0), (86, 180, 233), (0, 158, 115), (240, 228, 66), (0, 114, 178), (213, 94, 0),
           (204, 121, 167), (148, 103, 189), (140, 86, 75), (127, 201, 127), (255, 127, 80), (64, 224, 208), (188, 143, 143), (154, 205, 50)]


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("template"); ap.add_argument("out"); ap.add_argument("--depth", type=int, default=3)
    args = ap.parse_args()
    out = Path(args.out); out.mkdir(parents=True, exist_ok=True)
    solid, grid, _ = load_template(Path(args.template))
    b = Builder(solid, grid, args.depth)
    root = b.fit(solid, (0, 0, 0), 0, "body")
    parts: dict[str, trimesh.Trimesh] = {}
    b.emit(root, parts)
    scene, tinted = trimesh.Scene(), trimesh.Scene()
    top = {c["name"]: i + 1 for i, c in enumerate(root["children"])}
    for name, mesh in parts.items():
        scene.add_geometry(mesh, node_name=name, geom_name=name)
        key = next((k for k in top if name == k or name.startswith(k + "_")), None)
        m = mesh.copy(); m.visual.face_colors = [*PALETTE[top.get(key, 0) % len(PALETTE)], 255]
        tinted.add_geometry(m, node_name=name, geom_name=name)
    scene.export(out / "model.glb"); tinted.export(out / "parts_coloured.glb")
    # Each top-level lump as its own small template, with the fitter's parts for it, so one part can be scored alone.
    for c in root["children"]:
        d = out / "lumps" / c["name"]; d.mkdir(parents=True, exist_ok=True)
        lump = np.pad(c["lump"], 12)
        lg = Grid(grid.origin + (np.array(c["base"]) - 12) * grid.pitch, lump.shape, grid.pitch)
        np.savez_compressed(d / "solid.npz", solid=lump, origin=lg.origin, shape=lg.shape, pitch=lg.pitch)
        skin(lump, lg).export(d / "skin.glb")
        sub = trimesh.Scene()
        for name, mesh in parts.items():
            if (name == c["name"] or name.startswith(c["name"] + "_")) and not name.endswith("_port"):
                sub.add_geometry(mesh, node_name=name, geom_name=name)
        sub.export(d / "fitter.glb")
    # The body's own target: the template without the children's lumps.
    rest = solid.copy()
    for c in root["children"]:
        sl = tuple(slice(o, o + n) for o, n in zip(c["base"], c["lump"].shape))
        rest[sl] &= ~c["lump"]
        if c.get("mirror"):
            mx = tuple([slice(solid.shape[0] - sl[0].stop, solid.shape[0] - sl[0].start), sl[1], sl[2]])
            rest[mx] &= ~c["lump"][::-1]
    d = out / "lumps" / "body"; d.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(d / "solid.npz", solid=rest, origin=grid.origin, shape=grid.shape, pitch=grid.pitch)
    body = trimesh.Scene(); body.add_geometry(parts["body"], node_name="body", geom_name="body"); body.export(d / "fitter.glb")
    recipe = b.describe(root)
    (out / "recipe.json").write_text(json.dumps(recipe, indent=1) + "\n")
    def walk(n: dict, d: int = 0) -> None:
        extra = f", {len(n['cuts'])} cuts" if n["cuts"] else ""
        mir = " (mirrored)" if n["mirrored_to_port"] else ""
        print(f"{'  ' * d}{n['name']}: {n['family']} along {n['axis']}, {n['triangles']} tris, explains {n['explains_share_of_lump']:.0%}{extra}{mir}")
        for c in n["children"]:
            walk(c, d + 1)
    walk(recipe)
    print("parts", len(parts), "triangles", sum(len(m.faces) for m in parts.values()))


if __name__ == "__main__":
    main()
