"""Compare generated files within a drift tolerance (#2025).

The organic builds are not bit-reproducible across machines: skin weights, rest-pose coordinates, crease-angle normals
and wear are float-heavy, and the last bits depend on the CPU and the math library. `cadkit verify` and `promote()`
therefore compare structurally instead of byte for byte:

- GLBs: the node tree, names, mesh and primitive counts, material (palette role) names, attribute sets, skin joint names
  and hierarchy and the inverse bind matrices are **exact** (matrices within tolerance). Every float in the JSON (node
  transforms, material factors) is compared within the tolerance below. Mesh geometry is compared **by surface**
  (#2044), independent of vertex order and of how the surface is triangulated: per primitive, the triangle count
  (within a small grace), surface area and bounding box, then the distance between area-weighted surface samples of one
  triangle set and the nearest point on the other (both ways), and every vertex attribute (normals, texture
  coordinates, colour, skin weights per joint name) as a field interpolated at those sample points.
- `component.yaml`: parsed. Strings, lists, keys, integers (`triangles`) and booleans are exact; floats are within
  `YAML_FLOAT_TOL`.
- Everything else (`.tscn`, `.md`, ...): exact text.

Each tolerance is "well above machine noise, far below anything a person could see or a game rule could notice". The
GLB unit is metres, so a position tolerance of 5e-5 is 0.05 mm.
"""
from __future__ import annotations

import json
import struct
from pathlib import Path

import numpy as np
import yaml

# Positions (POSITION, and everything else that is a length in metres: node translations, the translation part of the
# inverse bind matrices). 0.05 mm: machine noise in tessellation and skinning maths is around 1e-6 m or less; the
# smallest feature a build script sets is a fraction of a millimetre, and no game rule reads a position that finely.
POSITION_TOL_M = 5e-5
# Normals, per component (unit vectors). 0.001 is about 0.06 degrees of lean, invisible in shading, and well above the
# float32 noise of a crease-angle area-weighted average (~1e-6).
NORMAL_TOL = 1e-3
# Skin weights, per component (they sum to 1). 0.0005 moves a vertex by at most 0.05% of a bone's offset, far below the
# 0.05 mm position tolerance for any bone offset in the sub's creatures (metres at most), and it is above the noise of
# the weight normalisation. Joint indices stay exact.
WEIGHT_TOL = 5e-4
# Texture coordinates, including the rest-pose coordinates in TEXCOORD_0/1: this fraction of the accessor's range
# (floored at one unit so a tiny range doesn't make the limit tiny). 1e-5 is a hundredth of a texel on a 1024 map.
UV_REL_TOL = 1e-5
# Vertex colour (COLOR_0, the wear weight) and material factors: 1/1000 of full scale, below 8-bit display precision.
COLOR_TOL = 1e-3
# Node rotations (quaternion components), scales, matrices, and the rotation part of the inverse bind matrices:
# unitless, so 5e-5 is about 0.006 degrees, far below what a pose or an attachment can show.
TRANSFORM_TOL = 5e-5
# Surface compare (#2044). Triangle count: a re-tessellation may add or drop a few triangles.
TRIANGLE_GRACE = 2
TRIANGLE_GRACE_REL = 0.005
# Surface area, relative; bounding box, metres.
AREA_REL_TOL = 2e-3
BBOX_TOL_M = 3e-4
# Distance from a surface sample to the other surface: the largest and the mean (metres). A few tenths of a millimetre.
SURFACE_MAX_TOL_M = 3e-4
SURFACE_MEAN_TOL_M = 5e-5
# Distances beyond this are not measured exactly (reported as "at least").
SURFACE_CAP_M = 5e-3
# Fields at sample points (looser than the per-entry limits above, since the sample sits up to SURFACE_MAX_TOL_M off).
NORMAL_ANGLE_DEG = 2.0
WEIGHT_FIELD_TOL = 2e-3
UV_FIELD_REL_TOL = 1e-3
COLOR_FIELD_TOL = 5e-3
SAMPLES_PER_PRIM = 2048
# Fields are compared only at samples at least this far (metres) from the edges of their triangle: at a crease or a UV
# seam the nearest triangle on the other mesh is a coin toss, and each side has a different, correct, value.
FIELD_EDGE_MARGIN_M = 5e-4
# Any other float accessor we have no reason to loosen.
DEFAULT_TOL = 1e-6
# Floats in component.yaml (extents, sizes, offsets in mm): 0.05 mm, the same as a position.
YAML_FLOAT_TOL = 0.05

# Keys whose value is an accessor index, and how to name them in a message.
_ACCESSOR_KEYS = {"indices", "inverseBindMatrices", "input", "output"}
_DROPPED = {"accessors", "bufferViews", "buffers"}     # resolved into the arrays that use them


def _limit(name: str, arr: np.ndarray) -> tuple[float, float, str]:
    """(tolerance, display scale, unit) for a float accessor, by its attribute name."""
    if name == "POSITION":
        return POSITION_TOL_M, 1000.0, "mm"
    if name == "NORMAL":
        return NORMAL_TOL, 1.0, ""
    if name.startswith("WEIGHTS"):
        return WEIGHT_TOL, 1.0, ""
    if name.startswith("TEXCOORD"):
        rng = float(arr.max() - arr.min()) if arr.size else 0.0
        return UV_REL_TOL * max(rng, 1.0), 1.0, ""
    if name.startswith("COLOR"):
        return COLOR_TOL, 1.0, ""
    if name == "inverseBindMatrices":
        return POSITION_TOL_M, 1000.0, "mm"          # rotation entries are unitless; see _ibm_limit
    return DEFAULT_TOL, 1.0, ""


def _parse(data: bytes) -> tuple[dict, bytes]:
    if len(data) < 20 or data[:4] != b"glTF":
        raise ValueError("not a GLB")
    jlen = struct.unpack_from("<I", data, 12)[0]
    return json.loads(data[20:20 + jlen]), data[20 + jlen + 8:]


def _accessor(doc: dict, blob: bytes, idx: int) -> np.ndarray:
    acc = doc["accessors"][idx]
    view = doc["bufferViews"][acc["bufferView"]]
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT2": 4, "MAT3": 9, "MAT4": 16}[acc["type"]]
    dtype = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}[acc["componentType"]]
    item = np.dtype(dtype).itemsize * width
    stride = view.get("byteStride") or item
    offset = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    if stride == item:
        a = np.frombuffer(blob, dtype, acc["count"] * width, offset)
    else:
        raw = np.frombuffer(blob, np.uint8, stride * (acc["count"] - 1) + item, offset)
        a = np.lib.stride_tricks.as_strided(raw, (acc["count"], item), (stride, 1)).copy().view(dtype)
    return a.reshape(acc["count"], width) if width > 1 else a.reshape(acc["count"])


def _resolve(doc: dict, blob: bytes) -> dict:
    """The JSON with every accessor reference replaced by its array, and the buffer bookkeeping dropped."""
    def walk(value, key=None, parent_key=None):
        if isinstance(value, dict):
            out = {}
            for k, v in value.items():
                if k in _DROPPED and parent_key is None:
                    continue
                if (k in _ACCESSOR_KEYS or key == "attributes") and isinstance(v, int) and not isinstance(v, bool):
                    out[k] = _accessor(doc, blob, v)
                else:
                    out[k] = walk(v, k, key)
            return out
        if isinstance(value, list):
            return [walk(v, key, parent_key) for v in value]
        return value
    return walk(doc)


def _amt(value: float, scale: float, unit: str) -> str:
    return f"{value * scale:.4g} {unit}".strip()


def _label(path: list) -> str:
    return "".join(f"[{p}]" if isinstance(p, int) else (f".{p}" if i else p) for i, p in enumerate(path))


def _where(doc: dict, path: list) -> str:
    """'in mesh body' / 'in node Rig' for a path into the resolved JSON, so a message names a thing, not an index."""
    if len(path) >= 2 and path[0] in ("meshes", "nodes", "materials", "skins") and isinstance(path[1], int):
        items = doc.get(path[0], [])
        if path[1] < len(items):
            name = items[path[1]].get("name")
            kind = {"meshes": "mesh", "nodes": "node", "materials": "material", "skins": "skin"}[path[0]]
            if name:
                return f" in {kind} {name}"
    return ""


def _float_limit(path: list) -> tuple[float, float, str, str]:
    """(tolerance, scale, unit, field) for a float inside the JSON (node transforms, material factors)."""
    last = next((p for p in reversed(path) if isinstance(p, str)), "")
    if last == "translation":
        return POSITION_TOL_M, 1000.0, "mm", "translation"
    if last in ("rotation", "scale", "matrix"):
        return TRANSFORM_TOL, 1.0, "", last
    return COLOR_TOL, 1.0, "", last or "value"


def _compare(a, b, path: list, doc: dict, out: list[str]) -> None:
    if isinstance(a, np.ndarray) or isinstance(b, np.ndarray):
        if not (isinstance(a, np.ndarray) and isinstance(b, np.ndarray)):
            out.append(f"{_label(path)}: differs in kind")
            return
        _compare_array(a, b, path, doc, out)
    elif isinstance(a, dict) and isinstance(b, dict):
        for k in sorted(set(a) | set(b)):
            if k not in a or k not in b:
                where = "only in the committed file" if k not in a else "only in the rebuilt file"
                out.append(f"{_label(path + [k])}{_where(doc, path)}: {where}")
            else:
                _compare(a[k], b[k], path + [k], doc, out)
    elif isinstance(a, list) and isinstance(b, list):
        if len(a) != len(b):
            out.append(f"{_label(path)}{_where(doc, path)}: count differs ({len(a)} committed, {len(b)} rebuilt)")
            return
        if a and all(isinstance(x, float) for x in a + b):                    # a float vector (translation, ...)
            tol, scale, unit, field = _float_limit(path)
            worst = max(abs(x - y) for x, y in zip(a, b))
            if worst > tol:
                out.append(f"{field} differs by up to {_amt(worst, scale, unit)}{_where(doc, path)}, "
                           f"limit {_amt(tol, scale, unit)} ({_label(path)})")
            return
        for i, (x, y) in enumerate(zip(a, b)):
            _compare(x, y, path + [i], doc, out)
    elif isinstance(a, float) or isinstance(b, float):
        if isinstance(a, (int, float)) and isinstance(b, (int, float)) and not isinstance(a, bool) and not isinstance(b, bool):
            tol, scale, unit, field = _float_limit(path)
            if abs(a - b) > tol:
                out.append(f"{field} differs by {_amt(abs(a - b), scale, unit)}, limit {_amt(tol, scale, unit)} ({_label(path)})")
        else:
            out.append(f"{_label(path)}: differs in kind")
    elif a != b:
        out.append(f"{_label(path)}{_where(doc, path)}: {a!r} committed, {b!r} rebuilt")


def _compare_array(a: np.ndarray, b: np.ndarray, path: list, doc: dict, out: list[str]) -> None:
    name = next((p for p in reversed(path) if isinstance(p, str)), "")
    where = _where(doc, path)
    if a.shape != b.shape:
        what = "vertex count" if name != "indices" and a.ndim else "count"
        if name == "indices":
            what = "index count"
        out.append(f"{name}{where}: {what} differs ({a.shape[0]} committed, {b.shape[0]} rebuilt) ({_label(path)})")
        return
    if a.dtype != b.dtype:
        out.append(f"{name}{where}: component type differs ({a.dtype} committed, {b.dtype} rebuilt)")
        return
    if not np.issubdtype(a.dtype, np.floating):                                # indices, joint ids: exact
        bad = np.flatnonzero((a != b).reshape(len(a), -1).any(axis=1)) if a.size else []
        if len(bad):
            out.append(f"{name}{where}: {len(bad)} of {len(a)} entries differ, first at {int(bad[0])} (exact match required)"
                       f" ({_label(path)})")
        return
    tol, scale, unit = _limit(name, a)
    if name == "inverseBindMatrices":                                          # rotation entries are unitless
        diff = np.abs(a.astype(float) - b.astype(float))
        trans = diff[:, 12:15].max(initial=0.0)
        rot = np.delete(diff, [12, 13, 14], axis=1).max(initial=0.0)
        if trans > POSITION_TOL_M:
            out.append(f"inverseBindMatrices{where}: translation differs by up to {trans * 1000:.4g} mm, limit "
                       f"{POSITION_TOL_M * 1000:.4g} mm ({_label(path)})")
        if rot > TRANSFORM_TOL:
            out.append(f"inverseBindMatrices{where}: rotation entries differ by up to {rot:.4g}, limit {TRANSFORM_TOL:.4g} ({_label(path)})")
        return
    diff = np.abs(a.astype(float) - b.astype(float))
    worst = float(diff.max(initial=0.0))
    if worst > tol or np.isnan(diff).any():
        row = int(np.argmax(diff.reshape(len(a), -1).max(axis=1))) if len(a) else 0
        label = {"POSITION": "positions", "NORMAL": "normals"}.get(name, name)
        out.append(f"{label} differ by up to {_amt(worst, scale, unit)}{where}, limit {_amt(tol, scale, unit)}, "
                   f"worst at entry {row} ({_label(path)})")


class _Prim:
    """One triangle-list primitive: its triangles and its vertex attributes as fields to interpolate."""

    def __init__(self, pos: np.ndarray, idx: np.ndarray | None, fields: dict[str, np.ndarray]):
        self.pos = pos.astype(float)
        flat = np.arange(len(pos)) if idx is None else idx.astype(np.int64)
        self.tri = flat[: len(flat) // 3 * 3].reshape(-1, 3)
        self.fields = fields
        corner = self.pos[self.tri]
        cross = np.cross(corner[:, 1] - corner[:, 0], corner[:, 2] - corner[:, 0])
        self.area_each = 0.5 * np.linalg.norm(cross, axis=1)
        self.area = float(self.area_each.sum())
        self.lo = corner.min(axis=1)
        self.hi = corner.max(axis=1)


def _is_float(arr) -> bool:
    return isinstance(arr, np.ndarray) and np.issubdtype(arr.dtype, np.floating)


def _skin_joint_names(doc: dict, mesh_index: int) -> list[str]:
    for node in doc.get("nodes", []):
        if node.get("mesh") == mesh_index and "skin" in node:
            skin = doc.get("skins", [])[node["skin"]]
            return [doc["nodes"][j].get("name", f"#{j}") for j in skin.get("joints", [])]
    return []


def _extract_geometry(res: dict) -> dict[tuple[int, int], _Prim]:
    """Pull each mesh primitive's buffers out of the resolved JSON into surface data, leaving behind a description of
    what the primitive has (attribute names, types, whether indexed, material role) that the tree compare keeps exact."""
    prims: dict[tuple[int, int], _Prim] = {}
    materials = res.get("materials", [])
    for mi, mesh in enumerate(res.get("meshes", [])):
        names = _skin_joint_names(res, mi)
        order = sorted(range(len(names)), key=lambda j: names[j])
        for pi, prim in enumerate(mesh.get("primitives", [])):
            attrs = prim.get("attributes", {})
            indices = prim.pop("indices", None)
            prim["indexed"] = indices is not None
            mat = prim.get("material")
            if isinstance(mat, int) and mat < len(materials):
                prim["material"] = materials[mat].get("name", mat)
            prim["attributes"] = {k: (f"{v.dtype}x{v.shape[1] if v.ndim > 1 else 1}" if isinstance(v, np.ndarray) else v)
                                  for k, v in attrs.items()}
            if prim.get("mode", 4) != 4 or not isinstance(attrs.get("POSITION"), np.ndarray):
                continue
            fields: dict[str, np.ndarray] = {}
            for k, v in attrs.items():
                if k == "POSITION" or not _is_float(v) or k.startswith("WEIGHTS"):
                    continue
                fields[k] = v.astype(float).reshape(len(v), -1)
            if names:
                dense = np.zeros((len(attrs["POSITION"]), len(names)))
                for n in range(8):
                    j, w = attrs.get(f"JOINTS_{n}"), attrs.get(f"WEIGHTS_{n}")
                    if not (isinstance(j, np.ndarray) and _is_float(w)):
                        break
                    rows = np.repeat(np.arange(len(j)), j.shape[1])
                    np.add.at(dense, (rows, np.minimum(j.reshape(-1).astype(int), len(names) - 1)), w.reshape(-1).astype(float))
                fields["weights"] = dense[:, order]         # columns by joint name, so the order of the joints is moot
            prims[(mi, pi)] = _Prim(attrs["POSITION"], indices, fields)
    return prims


def _closest(points: np.ndarray, prim: _Prim, cap: float) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """For each point, its distance to the nearest triangle of `prim` (capped), that triangle and the barycentric
    coordinates of the nearest point on it. Triangle -1 and distance `cap` where nothing is within `cap`."""
    n = len(points)
    dist = np.full(n, cap)
    tri_id = np.full(n, -1, dtype=np.int64)
    bary = np.zeros((n, 3))
    if not len(prim.tri):
        return dist, tri_id, bary
    corner = prim.pos[prim.tri]
    for s in range(0, n, 256):
        p = points[s:s + 256]
        near = ((p[:, None, :] >= prim.lo[None] - cap) & (p[:, None, :] <= prim.hi[None] + cap)).all(axis=2)
        pi, ti = np.nonzero(near)
        if not len(pi):
            continue
        d, b = _point_triangle(p[pi], corner[ti])
        order = np.lexsort((d, pi))                                  # by point, then by distance
        first = order[np.r_[True, pi[order][1:] != pi[order][:-1]]]
        best = d[first] < cap
        rows = s + pi[first][best]
        dist[rows], tri_id[rows], bary[rows] = d[first][best], ti[first][best], b[first][best]
    return dist, tri_id, bary


def _point_triangle(p: np.ndarray, t: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Distance from each point to its triangle (corners t[:, 0..2]) and barycentric coordinates of the closest point
    (Ericson, Real-Time Collision Detection, 5.1.5, vectorised)."""
    a, b, c = t[:, 0], t[:, 1], t[:, 2]
    ab, ac, ap = b - a, c - a, p - a
    d1, d2 = (ab * ap).sum(1), (ac * ap).sum(1)
    bp = p - b
    d3, d4 = (ab * bp).sum(1), (ac * bp).sum(1)
    cp = p - c
    d5, d6 = (ab * cp).sum(1), (ac * cp).sum(1)
    vc, vb, va = d1 * d4 - d3 * d2, d5 * d2 - d1 * d6, d3 * d6 - d5 * d4
    with np.errstate(divide="ignore", invalid="ignore"):
        # interior of the face
        denom = va + vb + vc
        v_f, w_f = vb / denom, vc / denom
        # edges
        v_ab, w_bc = d1 / (d1 - d3), (d4 - d3) / ((d4 - d3) + (d5 - d6))
        w_ac = d2 / (d2 - d6)
    n = len(p)
    u = np.zeros(n); v = np.zeros(n); w = np.zeros(n)
    face = np.ones(n, dtype=bool)

    def put(mask, uu, vv, ww):
        m = mask & face
        u[m], v[m], w[m] = uu[m], vv[m], ww[m]
        face[m] = False

    zero, one = np.zeros(n), np.ones(n)
    put((d1 <= 0) & (d2 <= 0), one, zero, zero)                                   # corner a
    put((d3 >= 0) & (d4 <= d3), zero, one, zero)                                  # corner b
    put((vc <= 0) & (d1 >= 0) & (d3 <= 0), 1 - v_ab, v_ab, zero)                  # edge ab
    put((d6 >= 0) & (d5 <= d6), zero, zero, one)                                  # corner c
    put((vb <= 0) & (d2 >= 0) & (d6 <= 0), 1 - w_ac, zero, w_ac)                  # edge ac
    put((va <= 0) & ((d4 - d3) >= 0) & ((d5 - d6) >= 0), zero, 1 - w_bc, w_bc)     # edge bc
    u[face], v[face], w[face] = (1 - v_f - w_f)[face], v_f[face], w_f[face]
    q = u[:, None] * a + v[:, None] * b + w[:, None] * c
    return np.linalg.norm(p - q, axis=1), np.stack([u, v, w], axis=1)


def _samples(prim: _Prim, seed: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Area-weighted points on the surface, plus the used vertices (up to the same number again): positions, triangle
    ids and barycentric coordinates. The seed is fixed so a run is repeatable."""
    if not len(prim.tri) or prim.area <= 0:
        return np.zeros((0, 3)), np.zeros(0, dtype=np.int64), np.zeros((0, 3))
    rng = np.random.default_rng(seed)
    tid = rng.choice(len(prim.tri), SAMPLES_PER_PRIM, p=prim.area_each / prim.area)
    r1, r2 = np.sqrt(rng.random(SAMPLES_PER_PRIM)), rng.random(SAMPLES_PER_PRIM)
    bary = np.stack([1 - r1, r1 * (1 - r2), r1 * r2], axis=1)
    count = min(len(prim.tri), SAMPLES_PER_PRIM)
    vt = np.unique(rng.integers(0, len(prim.tri), count))
    vb = np.zeros((len(vt), 3)); vb[:, 0] = 1.0                            # one corner of each chosen triangle
    tid, bary = np.concatenate([tid, vt]), np.concatenate([bary, vb])
    pts = (bary[:, :, None] * prim.pos[prim.tri[tid]]).sum(1)
    return pts, tid, bary


def _interp(prim: _Prim, name: str, tid: np.ndarray, bary: np.ndarray) -> np.ndarray:
    f = prim.fields[name][prim.tri[tid]]                                    # (n, 3, k)
    return (bary[:, :, None] * f).sum(1)


def _field_tol(name: str, a: np.ndarray, b: np.ndarray) -> tuple[float, str]:
    if name.startswith("TEXCOORD"):
        rng = float(max(a.max() - a.min(), b.max() - b.min())) if a.size and b.size else 0.0
        return UV_FIELD_REL_TOL * max(rng, 1.0), ""
    if name.startswith("COLOR"):
        return COLOR_FIELD_TOL, ""
    if name == "weights":
        return WEIGHT_FIELD_TOL, ""
    return DEFAULT_TOL, ""


# A callback `(label, {measure: value})` for tooling that wants the sizes seen, not just the verdict (the PR records them).
observer = None


def _prim_problems(a: _Prim, b: _Prim, label: str, seed: int) -> list[str]:
    """Surface compare of one primitive pair; `label` names it ('mesh body primitive 0 (trim_black)')."""
    out: list[str] = []
    grace = max(TRIANGLE_GRACE, int(TRIANGLE_GRACE_REL * max(len(a.tri), len(b.tri))))
    if abs(len(a.tri) - len(b.tri)) > grace:
        out.append(f"{label}: triangle count differs ({len(a.tri)} committed, {len(b.tri)} rebuilt), grace {grace}")
    if abs(a.area - b.area) > AREA_REL_TOL * max(a.area, b.area, 1e-12):
        out.append(f"{label}: surface area differs ({a.area * 1e4:.5g} cm2 committed, {b.area * 1e4:.5g} cm2 rebuilt), "
                   f"limit {AREA_REL_TOL * 100:.2g}%")
    if len(a.pos) and len(b.pos):
        lo = np.abs(a.pos[a.tri].reshape(-1, 3).min(0) - b.pos[b.tri].reshape(-1, 3).min(0)) if len(a.tri) and len(b.tri) else np.zeros(3)
        hi = np.abs(a.pos[a.tri].reshape(-1, 3).max(0) - b.pos[b.tri].reshape(-1, 3).max(0)) if len(a.tri) and len(b.tri) else np.zeros(3)
        box = float(max(lo.max(), hi.max()))
        if box > BBOX_TOL_M:
            out.append(f"{label}: bounding box differs by up to {box * 1000:.4g} mm, limit {BBOX_TOL_M * 1000:.4g} mm")
    if not len(a.tri) or not len(b.tri):
        return out
    worst_d, mean_d, worst_f = 0.0, 0.0, {}
    for (src, dst, tag) in ((a, b, "committed"), (b, a, "rebuilt")):
        pts, tid, bary = _samples(src, seed)
        dist, dtid, dbary = _closest(pts, dst, SURFACE_CAP_M)
        worst_d = max(worst_d, float(dist.max(initial=0.0)))
        mean_d = max(mean_d, float(dist.mean()) if len(dist) else 0.0)
        corner = src.pos[src.tri[tid]]
        opposite = np.stack([np.linalg.norm(corner[:, 2] - corner[:, 1], axis=1),
                             np.linalg.norm(corner[:, 0] - corner[:, 2], axis=1),
                             np.linalg.norm(corner[:, 1] - corner[:, 0], axis=1)], axis=1)
        height = bary * 2 * src.area_each[tid][:, None] / np.maximum(opposite, 1e-12)
        hit = (dtid >= 0) & (height.min(axis=1) >= FIELD_EDGE_MARGIN_M)
        for name in src.fields:
            if name not in dst.fields or not hit.any():
                continue
            va = _interp(src, name, tid[hit], bary[hit])
            vb = _interp(dst, name, dtid[hit], dbary[hit])
            if va.shape != vb.shape:
                continue
            if name == "NORMAL":
                na = va / np.maximum(np.linalg.norm(va, axis=1, keepdims=True), 1e-12)
                nb = vb / np.maximum(np.linalg.norm(vb, axis=1, keepdims=True), 1e-12)
                err = np.degrees(np.arccos(np.clip((na * nb).sum(1), -1.0, 1.0)))
                tol = NORMAL_ANGLE_DEG
            else:
                err = np.abs(va - vb).max(axis=1)
                tol, _ = _field_tol(name, src.fields[name], dst.fields[name])
            e = float(err.max(initial=0.0))
            if e > worst_f.get(name, (0.0, tol))[0]:
                worst_f[name] = (e, tol)
    if observer is not None:
        observer(label, {"surface_max_mm": worst_d * 1000, "surface_mean_mm": mean_d * 1000,
                         "area_rel": abs(a.area - b.area) / max(a.area, b.area, 1e-12),
                         **{f"field:{k}": e for k, (e, _) in worst_f.items()}})
    cap_note = "at least " if worst_d >= SURFACE_CAP_M else ""
    if worst_d > SURFACE_MAX_TOL_M:
        out.append(f"{label}: surface differs by {cap_note}{worst_d * 1000:.4g} mm at the worst point, limit "
                   f"{SURFACE_MAX_TOL_M * 1000:.4g} mm")
    if mean_d > SURFACE_MEAN_TOL_M:
        out.append(f"{label}: surface differs by {mean_d * 1000:.4g} mm on average, limit {SURFACE_MEAN_TOL_M * 1000:.4g} mm")
    for name, (e, tol) in sorted(worst_f.items()):
        if e > tol:
            if name == "weights":
                what = "skin weights (per joint name)"
            elif name == "NORMAL":
                what = "shading normals"
            else:
                what = name
            unit = " degrees" if name == "NORMAL" else ""
            out.append(f"{label}: {what} differ by up to {e:.4g}{unit} at surface points, limit {tol:.4g}{unit}")
    return out


def glb_problems(committed: bytes, rebuilt: bytes) -> list[str]:
    """What differs between two GLBs beyond the drift tolerances. Empty when they match within them."""
    if committed == rebuilt:
        return []
    try:
        doc_a, blob_a = _parse(committed)
        doc_b, blob_b = _parse(rebuilt)
        res_a, res_b = _resolve(doc_a, blob_a), _resolve(doc_b, blob_b)
        geo_a, geo_b = _extract_geometry(res_a), _extract_geometry(res_b)
    except (ValueError, KeyError, IndexError, struct.error) as e:
        return [f"cannot be read as a GLB ({e}); compared as bytes and they differ"]
    out: list[str] = []
    _compare(res_a, res_b, [], doc_a, out)
    for (mi, pi), pa in geo_a.items():
        pb = geo_b.get((mi, pi))
        if pb is None:
            continue
        mesh = res_a["meshes"][mi]
        role = mesh["primitives"][pi].get("material", "no material")
        label = f"mesh {mesh.get('name', mi)} primitive {pi} ({role})"
        out += _prim_problems(pa, pb, label, 1000 * mi + pi)
    return out


def _compare_yaml(a, b, path: list, out: list[str]) -> None:
    label = _label(path) or "(top level)"
    if isinstance(a, dict) and isinstance(b, dict):
        for k in sorted(set(a) | set(b), key=str):
            if k not in a or k not in b:
                out.append(f"{_label(path + [k])}: {'only in the rebuilt file' if k not in a else 'only in the committed file'}")
            else:
                _compare_yaml(a[k], b[k], path + [k], out)
    elif isinstance(a, list) and isinstance(b, list):
        if len(a) != len(b):
            out.append(f"{label}: list length differs ({len(a)} committed, {len(b)} rebuilt)")
            return
        for i, (x, y) in enumerate(zip(a, b)):
            _compare_yaml(x, y, path + [i], out)
    elif (isinstance(a, float) or isinstance(b, float)) and all(
            isinstance(v, (int, float)) and not isinstance(v, bool) for v in (a, b)):
        if abs(a - b) > YAML_FLOAT_TOL:
            out.append(f"{label} differs by {abs(a - b):.4g}, limit {YAML_FLOAT_TOL:g} ({a!r} committed, {b!r} rebuilt)")
    elif a != b or type(a) is not type(b):
        out.append(f"{label}: {a!r} committed, {b!r} rebuilt")


def yaml_problems(committed: str, rebuilt: str) -> list[str]:
    """What differs between two component.yaml texts, parsed: floats within YAML_FLOAT_TOL, everything else exact."""
    if committed == rebuilt:
        return []
    try:
        a, b = yaml.safe_load(committed), yaml.safe_load(rebuilt)
    except yaml.YAMLError as e:
        return [f"cannot be parsed as YAML ({e})"]
    out: list[str] = []
    _compare_yaml(a, b, [], out)
    return out


PNG_MEAN_TOL = 2.0     # baked maps: mean absolute difference allowed, out of 255 (Cycles' AO sampling differs between CPUs)


def png_problems(committed: Path, rebuilt: Path) -> list[str]:
    """Baked maps match when they have the same size and mode and differ by little on average."""
    if committed.read_bytes() == rebuilt.read_bytes():
        return []
    import numpy as np
    from PIL import Image
    a, b = Image.open(committed), Image.open(rebuilt)
    if a.size != b.size or a.mode != b.mode:
        return [f"image {a.size} {a.mode} vs {b.size} {b.mode}"]
    mean = float(np.abs(np.asarray(a, dtype=float) - np.asarray(b, dtype=float)).mean())
    return [f"image differs (mean {mean:.2f} of 255)"] if mean > PNG_MEAN_TOL else []


def file_problems(committed: Path, rebuilt: Path) -> list[str]:
    """What differs between a committed file and its rebuilt twin, by kind. Empty means they match within tolerance."""
    if committed.suffix == ".glb":
        return glb_problems(committed.read_bytes(), rebuilt.read_bytes())
    if committed.name == "component.yaml":
        return yaml_problems(committed.read_text(), rebuilt.read_text())
    if committed.suffix == ".png":
        return png_problems(committed, rebuilt)
    return [] if committed.read_bytes() == rebuilt.read_bytes() else ["text differs"]


# --- baked maps: checked against the GLB they were baked onto, not by comparing PNG bytes -------------------------------
STAMP_KEY = "cadkit_bake"
BBOX_STAMP_TOL_M = 0.001


def glb_bbox(glb: Path) -> list[list[float]]:
    """The bounding box (metres) of every POSITION in a GLB, as [[min xyz], [max xyz]]."""
    import numpy as np
    doc, blob = _parse(glb.read_bytes())
    pts = [_accessor(doc, blob, prim["attributes"]["POSITION"]) for mesh in doc.get("meshes", []) for prim in mesh["primitives"]]
    allp = np.concatenate(pts) if pts else np.zeros((1, 3))
    return [allp.min(0).round(5).tolist(), allp.max(0).round(5).tolist()]


def stamp_map(png: Path, glb: Path) -> None:
    """Record in a baked map which GLB it was baked onto (its hash) and that GLB's bounds."""
    import hashlib
    from PIL import Image
    from PIL.PngImagePlugin import PngInfo
    info = PngInfo()
    info.add_text(STAMP_KEY, json.dumps({"glb_sha256": hashlib.sha256(glb.read_bytes()).hexdigest(), "bbox_m": glb_bbox(glb)}))
    with Image.open(png) as im:
        im.load()
        im.save(png, pnginfo=info)


def _stamp(png: Path) -> dict | None:
    from PIL import Image
    with Image.open(png) as im:
        raw = im.text.get(STAMP_KEY) if hasattr(im, "text") else None
    try:
        return json.loads(raw) if raw else None
    except ValueError:
        return None


def map_problems(png: Path, glb: Path, rebuilt_glb: Path | None = None) -> list[str]:
    """What is wrong with a baked map: missing, baked onto a different GLB than `glb`, or stale (baked from geometry whose
    bounds are not those of `rebuilt_glb`, the GLB the build script makes now)."""
    import hashlib
    if not png.is_file():
        return ["missing; run `cadkit build`"]
    st = _stamp(png)
    if st is None:
        return ["carries no bake stamp; run `cadkit build`"]
    if not glb.is_file():
        return [f"its GLB {glb.name} is missing"]
    if st.get("glb_sha256") != hashlib.sha256(glb.read_bytes()).hexdigest():
        return [f"was baked for a different GLB than {glb.name}; run `cadkit build`"]
    if rebuilt_glb is not None:
        a, b = st.get("bbox_m"), glb_bbox(rebuilt_glb)
        worst = max(abs(x - y) for ra, rb in zip(a, b) for x, y in zip(ra, rb))
        if worst > BBOX_STAMP_TOL_M:
            return [f"is stale: baked from geometry that differs from the build script's by {worst * 1000:.3g} mm; run `cadkit build`"]
    return []
