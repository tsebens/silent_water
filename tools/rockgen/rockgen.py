"""Seeded rock generator: gravel patches, cobbles, boulders, outcrops and monoliths, written as GLBs.

    uv run rockgen.py <class> [--variant N] [--seed S] [-o out.glb]
    uv run rockgen.py --library <dir> [--variants 8] [--seed S]       # every class, every variant

Rocks are faceted (#2299): each is one or more blocks cut from a box by planes, with bevelled edges and corners, cut at
a flat base, scaled into its class's size range and shifted so the base sits `burial` below the origin plane (shaping
is in `facet.py`). Output has smooth normals over shared vertices (decision #1153; a face's middle has vertices of its
own, so faces still shade flat), vertex colours on the visual mesh only (edge wear, crevice, per-rock seed, crack cell
size), and
surfaces named by palette role. Boulders, outcrops and monoliths also emit a `-convcol` node: a convex solid round the
whole rock, for collision.

The same class, variant and seed always give the same bytes. Frame: origin at the rock's footprint centre, y up.
"""
from __future__ import annotations

import argparse
import json
import struct
from dataclasses import dataclass, field
from functools import lru_cache
from pathlib import Path

import numpy as np

import facet
from profiles import CRACK_SCALE_M, FORM_PATCH, PROFILES, ROLE_WEIGHTS


@dataclass
class Mesh:
    """An indexed triangle mesh, counter-clockwise outward, with one palette role per triangle."""
    verts: np.ndarray                        # (V, 3) float64
    tris: np.ndarray                         # (T, 3) int
    roles: list[str] = field(default_factory=list)   # length T
    colors: np.ndarray | None = None         # (V, 4) float32 COLOR_0: edge wear, crevice, rock seed, crack cell (visual only)


@dataclass
class Rock:
    name: str
    visual: Mesh
    convcol: Mesh | None
    burial: float
    base_y: float                            # height of the flat base plane (== -burial)


# --- icosphere -----------------------------------------------------------------------------------------------------

@lru_cache(maxsize=None)
def icosphere(level: int) -> tuple[np.ndarray, np.ndarray]:
    t = (1 + 5 ** 0.5) / 2
    v = [(-1, t, 0), (1, t, 0), (-1, -t, 0), (1, -t, 0), (0, -1, t), (0, 1, t), (0, -1, -t), (0, 1, -t),
         (t, 0, -1), (t, 0, 1), (-t, 0, -1), (-t, 0, 1)]
    f = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6),
         (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10),
         (8, 6, 7), (9, 8, 1)]
    verts = [np.array(p, float) / np.linalg.norm(p) for p in v]
    for _ in range(level):
        cache: dict[tuple[int, int], int] = {}

        def mid(a: int, b: int) -> int:
            key = (min(a, b), max(a, b))
            if key not in cache:
                m = verts[a] + verts[b]
                verts.append(m / np.linalg.norm(m))
                cache[key] = len(verts) - 1
            return cache[key]

        nf = []
        for a, b, c in f:
            ab, bc, ca = mid(a, b), mid(b, c), mid(c, a)
            nf += [(a, ab, ca), (b, bc, ab), (c, ca, bc), (ab, bc, ca)]
        f = nf
    return np.array(verts), np.array(f, dtype=np.int64)


# --- noise ---------------------------------------------------------------------------------------------------------

class Noise:
    """Seeded 3D value noise on a hashed lattice, in 0..1."""

    def __init__(self, rng: np.random.Generator) -> None:
        self.table = rng.random(256)
        self.offset = rng.random(3) * 100.0

    def _lat(self, ix, iy, iz):
        h = (ix * 73856093) ^ (iy * 19349663) ^ (iz * 83492791)
        return self.table[h & 255]

    def value(self, p: np.ndarray) -> np.ndarray:
        p = p + self.offset
        i = np.floor(p).astype(np.int64)
        f = p - i
        s = f * f * (3 - 2 * f)
        out = 0.0
        for dx in (0, 1):
            for dy in (0, 1):
                for dz in (0, 1):
                    w = (s[:, 0] if dx else 1 - s[:, 0]) * (s[:, 1] if dy else 1 - s[:, 1]) * (s[:, 2] if dz else 1 - s[:, 2])
                    out = out + w * self._lat(i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz)
        return out

    def fbm(self, p: np.ndarray, octaves: int = 4, ridged: bool = False) -> np.ndarray:
        """Layered noise in about -0.5..0.5. Ridged folds each octave so creases run through the surface."""
        total, amp, norm, freq = 0.0, 1.0, 0.0, 1.0
        for _ in range(octaves):
            n = self.value(p * freq)
            n = 1 - np.abs(2 * n - 1) if ridged else n
            total = total + amp * n
            norm += amp
            amp *= 0.5
            freq *= 2.0
        return total / norm - 0.5


# --- shaping -------------------------------------------------------------------------------------------------------

def _finish(pts: np.ndarray, scale: float, centre: np.ndarray, burial: float, ymin: float) -> np.ndarray:
    out = (pts - centre) * scale
    out[:, 1] = (pts[:, 1] - ymin) * scale - burial
    return out


def make_rock(cls: str, variant: int, seed: int = 0) -> Rock:
    """One rock: faceted blocks (`facet.py`) cut at a flat base, scaled into the class's size range and buried."""
    p = PROFILES[cls]
    rng = np.random.default_rng(np.random.SeedSequence([p.class_id, variant, seed]))
    names, weights = zip(*ROLE_WEIGHTS)
    role = str(rng.choice(names, p=weights))
    target = float(rng.uniform(p.size_min, p.size_max))
    blocks, base_y = facet.cut_base(facet.draw_blocks(p, rng), p.base_flat)
    v, tris, wear, crevice = facet.mesh_blocks(blocks, p.wear_band, rng, base_y)
    lo, hi = v.min(axis=0), v.max(axis=0)
    ext = hi - lo
    scale = target / float(max(ext[0], ext[2]) if p.form == FORM_PATCH else ext.max())
    centre = np.array([(lo[0] + hi[0]) / 2, 0.0, (lo[2] + hi[2]) / 2])
    visual = Mesh(_finish(v, scale, centre, p.burial, base_y), tris, [role] * len(tris))
    seed_value = rock_seed_value(p.class_id, variant, seed)
    crack = np.full(len(v), min(1.0, p.crack * target / CRACK_SCALE_M))
    visual.colors = np.stack([wear, crevice, np.full(len(v), seed_value), crack], axis=1).astype(np.float32)
    hull = None
    if p.convcol:
        hv, ht = facet.support_hull(v, base_y)
        hull = Mesh(_finish(hv, scale, centre, p.burial, base_y), ht, [role] * len(ht))
    return Rock(f"{cls}_{variant:02d}", visual, hull, p.burial, -p.burial)


# --- convexity ------------------------------------------------------------------------------------------------------

CONVEXITY_DEADZONE = 0.08    # a smooth sphere of this library's density measures about 0.03..0.07: below this is "flat"
CONVEXITY_SCALE = 0.35       # measure above the dead zone that counts as full edge wear or full crevice


def vertex_convexity(m: Mesh) -> np.ndarray:
    """Dimensionless signed convexity per vertex: positive on convex edges, negative in crevices.

    The umbrella Laplacian (mean of the neighbours minus the vertex) projected on the smooth normal is negative where
    the surface bulges out, and is divided by the mean edge length so it does not depend on the rock's size."""
    v, t = m.verts, m.tris
    pairs = np.concatenate([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]])
    pairs = np.unique(np.concatenate([pairs, pairs[:, ::-1]]), axis=0)
    total = np.zeros_like(v)
    np.add.at(total, pairs[:, 0], v[pairs[:, 1]])
    count = np.bincount(pairs[:, 0], minlength=len(v)).astype(float)
    count[count == 0] = 1.0
    lap = total / count[:, None] - v
    edge = float(np.linalg.norm(v[pairs[:, 0]] - v[pairs[:, 1]], axis=1).mean())
    return -np.sum(lap * vertex_normals(m), axis=1) / edge


def convexity_colors(m: Mesh, seed_value: float) -> np.ndarray:
    """COLOR_0 for a visual mesh: R = edge wear 0..1, G = crevice depth 0..1, B = a per-rock random value 0..1."""
    k = vertex_convexity(m)
    wear = np.clip((k - CONVEXITY_DEADZONE) / CONVEXITY_SCALE, 0.0, 1.0)
    crevice = np.clip((-k - CONVEXITY_DEADZONE) / CONVEXITY_SCALE, 0.0, 1.0)
    return np.stack([wear, crevice, np.full(len(k), seed_value)], axis=1).astype(np.float32)


def rock_seed_value(class_id: int, variant: int, seed: int) -> float:
    """The per-rock random value, drawn from its own stream so it never disturbs the shape's draws."""
    return float(np.random.default_rng(np.random.SeedSequence([class_id, variant, seed, 0xC010])).random())


# --- normals and GLB -----------------------------------------------------------------------------------------------

def vertex_normals(m: Mesh) -> np.ndarray:
    """Area-weighted smooth normals over the shared vertices."""
    v, t = m.verts, m.tris
    fn = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]])
    n = np.zeros_like(v)
    for k in range(3):
        np.add.at(n, t[:, k], fn)
    length = np.linalg.norm(n, axis=1)
    length[length < 1e-12] = 1.0
    return n / length[:, None]


def write_glb(rock: Rock, path: Path) -> None:
    buf = bytearray()
    views: list[dict] = []
    accessors: list[dict] = []
    meshes: list[dict] = []
    nodes: list[dict] = []
    materials: list[dict] = []
    mat_index: dict[str, int] = {}

    def add(arr: np.ndarray, kind: str, comp: int, target: int, bounds: bool = False) -> int:
        while len(buf) % 4:
            buf.append(0)
        data = arr.tobytes()
        views.append({"buffer": 0, "byteOffset": len(buf), "byteLength": len(data), "target": target})
        buf.extend(data)
        acc = {"bufferView": len(views) - 1, "componentType": comp, "count": int(arr.shape[0]), "type": kind}
        if bounds:
            acc["min"], acc["max"] = [float(x) for x in arr.min(axis=0)], [float(x) for x in arr.max(axis=0)]
        accessors.append(acc)
        return len(accessors) - 1

    for name, m in ((rock.name, rock.visual), (rock.name + "-convcol", rock.convcol)):
        if m is None:
            continue
        pos = m.verts.astype(np.float32)
        nrm = vertex_normals(m).astype(np.float32)
        pa, na = add(pos, "VEC3", 5126, 34962, True), add(nrm, "VEC3", 5126, 34962)
        ca = add(m.colors.astype(np.float32), "VEC%d" % m.colors.shape[1], 5126, 34962) if m.colors is not None else None
        prims = []
        for role in dict.fromkeys(m.roles):
            if role not in mat_index:
                mat_index[role] = len(materials)
                materials.append({"name": role, "pbrMetallicRoughness": {"baseColorFactor": [1, 1, 1, 1],
                                                                          "metallicFactor": 0.0, "roughnessFactor": 1.0}})
            sel = m.tris[np.array([r == role for r in m.roles])].astype(np.uint32)
            attrs = {"POSITION": pa, "NORMAL": na}
            if ca is not None:
                attrs["COLOR_0"] = ca
            prims.append({"attributes": attrs, "indices": add(sel.reshape(-1), "SCALAR", 5125, 34963),
                          "material": mat_index[role]})
        meshes.append({"name": name, "primitives": prims})
        nodes.append({"name": name, "mesh": len(meshes) - 1})
    doc = {"asset": {"version": "2.0", "generator": "tools/rockgen/rockgen.py"},
           "scene": 0, "scenes": [{"name": rock.name, "nodes": list(range(len(nodes)))}],
           "nodes": nodes, "meshes": meshes, "materials": materials, "accessors": accessors, "bufferViews": views,
           "buffers": [{"byteLength": len(buf)}]}
    js = json.dumps(doc, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    buf.extend(b"\0" * (-len(buf) % 4))
    total = 12 + 8 + len(js) + 8 + len(buf)
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, total))
        f.write(struct.pack("<I4s", len(js), b"JSON") + js)
        f.write(struct.pack("<I4s", len(buf), b"BIN\0") + bytes(buf))


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cls", nargs="?", choices=sorted(PROFILES))
    ap.add_argument("--variant", type=int, default=0)
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("-o", "--out", type=Path)
    ap.add_argument("--library", type=Path, help="write every class and variant into this directory")
    ap.add_argument("--variants", type=int, default=8)
    a = ap.parse_args()
    if a.library:
        for cls in PROFILES:
            for v in range(a.variants):
                r = make_rock(cls, v, a.seed)
                write_glb(r, a.library / f"{r.name}.glb")
                print(f"{r.name}: {len(r.visual.tris)} triangles")
        return
    if not a.cls:
        ap.error("give a class or --library")
    r = make_rock(a.cls, a.variant, a.seed)
    out = a.out or Path(f"{r.name}.glb")
    write_glb(r, out)
    print(f"wrote {out} ({len(r.visual.tris)} triangles)")


if __name__ == "__main__":
    main()
