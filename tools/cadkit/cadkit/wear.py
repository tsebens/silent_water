"""Wear: where a generated surface would be worn through, as a per-vertex weight in [0, 1] (docs/asset_process.md, 6.8).

Two things raise the weight, and the larger wins:

- **Convex edges.** A mesh edge whose two faces meet at `MIN_ANGLE_DEG` or more, bulging outwards, is a worn edge.
  The weight falls linearly from 1 on the edge to 0 at `BAND_MM` from it. Concave edges (an inner corner) never wear.
- **Wear sources.** A solid built with `wear_source=True` (a handle, a lever, a seat edge) raises the weight on every
  surface within `SOURCE_RADIUS_MM` of its bounding box: 1 on the source, 0 at the radius.

The weight is carried by vertices and interpolated across triangles, so a large face with four corners would smear the
band over the whole face. `refine` therefore splits edges that cross a gradient until the band is resolved: a triangle
with an edge longer than `BAND_MM` whose weight is not constant along it is split at the midpoint, with the same
midpoint on both sides of a shared edge (no T-junctions). A face that stays clear of every edge and source is never split.

Everything is in millimetres inside this module; the public functions take and return metres, as `solids` does.
"""
from __future__ import annotations

import numpy as np

BAND_MM = 8.0            # the worn band along a convex edge: weight 1 on the edge, 0 at this distance
MIN_ANGLE_DEG = 30.0     # a convex edge sharper than this (the angle between the face normals) wears
SOURCE_RADIUS_MM = 60.0  # reach of a wear source: weight 1 on its bounding box, 0 at this distance
SOURCE_STEP_MM = 30.0    # the source gradient is resolved no finer than this
LOW = 0.1                # "unworn": the centre of a face away from every edge and source stays below this
MAX_ROUNDS = 10
_CHUNK = 20000


def _tris(pos_m: np.ndarray) -> np.ndarray:
    return np.asarray(pos_m, dtype=np.float64).reshape(-1, 3, 3) * 1000.0


def convex_edges(tri: np.ndarray, min_angle_deg: float = MIN_ANGLE_DEG) -> np.ndarray:
    """The convex sharp edges of a triangle soup (k, 3, 3) in mm, as segments (m, 2, 3). Vertices are welded to 1e-4 mm;
    only an edge with exactly two faces counts (an open or non-manifold edge is not an edge between two faces)."""
    if len(tri) == 0:
        return np.zeros((0, 2, 3))
    key = np.round(tri.reshape(-1, 3) * 1e4).astype(np.int64)
    _, vid = np.unique(key, axis=0, return_inverse=True)
    vid = vid.reshape(-1, 3)
    raw = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    ln = np.linalg.norm(raw, axis=1, keepdims=True)
    nrm = raw / np.maximum(ln, 1e-30)
    edges: dict[tuple[int, int], list[tuple[int, int]]] = {}
    for t in range(len(tri)):
        if ln[t, 0] <= 1e-12:
            continue
        for i in range(3):
            a, b = int(vid[t, i]), int(vid[t, (i + 1) % 3])
            edges.setdefault((min(a, b), max(a, b)), []).append((t, i))
    cos_max = np.cos(np.radians(min_angle_deg))
    out = []
    for key_, users in sorted(edges.items()):
        if len(users) != 2:
            continue
        (ta, ia), (tb, ib) = users
        opposite_b = tri[tb, (ib + 2) % 3]
        if np.dot(nrm[ta], nrm[tb]) <= cos_max and np.dot(nrm[ta], opposite_b - tri[ta, ia]) < -1e-6:
            out.append((tri[ta, ia], tri[ta, (ia + 1) % 3]))
    return np.array(out).reshape(-1, 2, 3)


class Field:
    """The wear weight as a function of position (mm): `edges` are convex segments, `sources` are boxes (lo, hi) in mm."""

    def __init__(self, edges: np.ndarray, sources: list[tuple] | None = None):
        self.edges = np.asarray(edges, dtype=np.float64).reshape(-1, 2, 3)
        self.sources = [(np.asarray(lo, float), np.asarray(hi, float)) for lo, hi in (sources or [])]

    def edge_weight(self, p: np.ndarray) -> np.ndarray:
        p = np.asarray(p, dtype=np.float64).reshape(-1, 3)
        best = np.full(len(p), np.inf)
        if len(self.edges):
            a, b = self.edges[:, 0], self.edges[:, 1]
            ab = b - a
            den = np.maximum((ab * ab).sum(axis=1), 1e-30)
            for lo in range(0, len(p), _CHUNK):
                q = p[lo:lo + _CHUNK, None, :] - a[None]
                t = np.clip((q * ab[None]).sum(axis=2) / den[None], 0.0, 1.0)
                d = np.linalg.norm(q - t[..., None] * ab[None], axis=2)
                best[lo:lo + _CHUNK] = d.min(axis=1)
        return np.clip(1.0 - best / BAND_MM, 0.0, 1.0)

    def source_weight(self, p: np.ndarray) -> np.ndarray:
        p = np.asarray(p, dtype=np.float64).reshape(-1, 3)
        w = np.zeros(len(p))
        for lo, hi in self.sources:
            d = np.linalg.norm(np.maximum(np.maximum(lo - p, p - hi), 0.0), axis=1)
            w = np.maximum(w, np.clip(1.0 - d / SOURCE_RADIUS_MM, 0.0, 1.0))
        return w

    def weight(self, p: np.ndarray) -> np.ndarray:
        return np.maximum(self.edge_weight(p), self.source_weight(p))


def _split_mask(field: Field, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """Which edges (a[i], b[i]) need a midpoint: long enough and crossing a gradient of the edge or the source field."""
    m = (a + b) / 2.0
    length = np.linalg.norm(b - a, axis=1)
    out = np.zeros(len(a), dtype=bool)
    if len(field.edges):
        wa, wb, wm = field.edge_weight(a), field.edge_weight(b), field.edge_weight(m)
        out |= (length > BAND_MM) & ~((wa == wb) & (wb == wm))
    if field.sources:
        wa, wb, wm = field.source_weight(a), field.source_weight(b), field.source_weight(m)
        out |= (length > SOURCE_STEP_MM) & ~((wa == wb) & (wb == wm))
    return out


def _split_tri(v: np.ndarray, mask: tuple[bool, bool, bool]) -> list[np.ndarray]:
    n = sum(mask)
    if n == 0:
        return [v]
    if n == 1:
        r = mask.index(True)
        a, b, c = v[r], v[(r + 1) % 3], v[(r + 2) % 3]
        m = (a + b) / 2.0
        return [np.array([a, m, c]), np.array([m, b, c])]
    if n == 3:
        a, b, c = v
        mab, mbc, mca = (a + b) / 2.0, (b + c) / 2.0, (c + a) / 2.0
        return [np.array(x) for x in ([a, mab, mca], [mab, b, mbc], [mca, mbc, c], [mab, mbc, mca])]
    r = mask.index(False)                                  # the one unsplit edge is a-b
    a, b, c = v[r], v[(r + 1) % 3], v[(r + 2) % 3]
    mbc, mca = (b + c) / 2.0, (c + a) / 2.0
    quad = ([a, b, mbc], [a, mbc, mca]) if np.linalg.norm(a - mbc) <= np.linalg.norm(b - mca) else \
        ([a, b, mca], [b, mbc, mca])
    return [np.array([mbc, c, mca]), *[np.array(x) for x in quad]]


def refine(tri: np.ndarray, field: Field) -> np.ndarray:
    """Split the triangles (k, 3, 3, mm) until the band is resolved. A scene with no edge and no source is returned as is."""
    for _ in range(MAX_ROUNDS):
        a = tri[:, [0, 1, 2]].reshape(-1, 3)
        b = tri[:, [1, 2, 0]].reshape(-1, 3)
        mask = _split_mask(field, a, b).reshape(-1, 3)
        if not mask.any():
            break
        out: list[np.ndarray] = []
        for v, mk in zip(tri, mask):
            out.extend(_split_tri(v, (bool(mk[0]), bool(mk[1]), bool(mk[2]))))
        tri = np.array(out)
    return tri


def sources_mm(shapes: list) -> list[tuple]:
    """Bounding boxes (lo, hi) in mm of build123d shapes."""
    out = []
    for s in shapes:
        bb = s.bounding_box()
        out.append(((bb.min.X, bb.min.Y, bb.min.Z), (bb.max.X, bb.max.Y, bb.max.Z)))
    return out


def apply(pos_m: np.ndarray, sources: list[tuple] | None = None) -> tuple[np.ndarray, np.ndarray]:
    """One solid's triangle corners (3k, 3) in metres -> (corners after edge-band subdivision, weight per corner).
    `sources` are bounding boxes in mm of the scene's wear sources (see `sources_mm`)."""
    tri = _tris(pos_m)
    field = Field(convex_edges(tri), sources)
    if len(field.edges) or field.sources:
        tri = refine(tri, field)
    corners = tri.reshape(-1, 3)
    return (corners / 1000.0).astype(np.float32), field.weight(corners).astype(np.float32)
