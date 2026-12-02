"""Compare generated files within a drift tolerance (#2025).

The organic builds are not bit-reproducible across machines: skin weights, rest-pose coordinates, crease-angle normals
and wear are float-heavy, and the last bits depend on the CPU and the math library. `cadkit verify` and `promote()`
therefore compare structurally instead of byte for byte:

- GLBs: the node tree, names, mesh and primitive counts, material (palette role) names, attribute sets, skin joint names
  and hierarchy, vertex and index counts, joint indices and index buffers are **exact**. Every float accessor and every
  float in the JSON (node transforms, material factors) is compared element by element within the tolerance below.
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


def glb_problems(committed: bytes, rebuilt: bytes) -> list[str]:
    """What differs between two GLBs beyond the drift tolerances. Empty when they match within them."""
    if committed == rebuilt:
        return []
    try:
        doc_a, blob_a = _parse(committed)
        doc_b, blob_b = _parse(rebuilt)
        res_a, res_b = _resolve(doc_a, blob_a), _resolve(doc_b, blob_b)
    except (ValueError, KeyError, IndexError, struct.error) as e:
        return [f"cannot be read as a GLB ({e}); compared as bytes and they differ"]
    out: list[str] = []
    _compare(res_a, res_b, [], doc_a, out)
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


def file_problems(committed: Path, rebuilt: Path) -> list[str]:
    """What differs between a committed file and its rebuilt twin, by kind. Empty means they match within tolerance."""
    if committed.suffix == ".glb":
        return glb_problems(committed.read_bytes(), rebuilt.read_bytes())
    if committed.name == "component.yaml":
        return yaml_problems(committed.read_text(), rebuilt.read_text())
    return [] if committed.read_bytes() == rebuilt.read_bytes() else ["text differs"]
