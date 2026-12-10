"""Faceted rock shaping (#2299): a block is a convex solid cut from a box by planes, with every edge and corner cut
again as a flat bevel. Bigger rocks are several blocks: a cluster leaning together, or beds of jointed blocks stacked
and tilted as one. Each block is its own closed mesh; blocks overlap, and the overlap is where crevices are written.

Vertex data (COLOR_0): R = edge wear, 1 on the bevels and the rim of each face, 0 in a face's middle; G = crevice,
how deep a vertex sits inside a neighbouring block; B is the per-rock seed, added by the caller.
"""
from __future__ import annotations

import numpy as np

from profiles import FORM_BEDS, FORM_CLUSTER, FORM_PATCH, Profile

EPS = 1e-7
WELD_DECIMALS = 5
DOWN = np.array([0.0, -1.0, 0.0])
CREVICE_DEPTH = 0.03         # overlap depth, as a fraction of the rock's size, that reads as a full crevice
MIN_STANDING = 0.6           # a block cut by the base plane is dropped if less than this share of its height is left,
MIN_RISE = 0.12              # or if it rises less than this share of the whole rock's height above the base
RETRIES = 8


def box(half: np.ndarray) -> list[dict]:
    x, y, z = half
    c = np.array([[-x, -y, -z], [x, -y, -z], [x, y, -z], [-x, y, -z], [-x, -y, z], [x, -y, z], [x, y, z], [-x, y, z]], float)
    quads = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (2, 3, 7, 6), (1, 2, 6, 5), (0, 4, 7, 3)]
    norms = [(0, 0, -1), (0, 0, 1), (0, -1, 0), (0, 1, 0), (1, 0, 0), (-1, 0, 0)]
    return [{"pts": c[list(q)], "n": np.array(n, float), "bevel": False} for q, n in zip(quads, norms)]


def clip(faces: list[dict], n: np.ndarray, h: float, bevel: bool = False) -> list[dict]:
    """The part of a convex solid with n.x <= h. Faces are polygons, counter-clockwise from outside; the cut is a new face."""
    out, cut = [], []
    for f in faces:
        p = f["pts"]
        d = p @ n - h
        if (d <= EPS).all():
            out.append(f)
            continue
        if (d >= -EPS).all():
            continue
        new = []
        for i in range(len(p)):
            a, b, da, db = p[i], p[(i + 1) % len(p)], d[i], d[(i + 1) % len(p)]
            if da <= EPS:
                new.append(a)
            if (da < -EPS and db > EPS) or (da > EPS and db < -EPS):
                x = a + (b - a) * (da / (da - db))
                new.append(x)
                cut.append(x)
        if len(new) >= 3:
            out.append({**f, "pts": np.array(new)})
    if len(cut) >= 3:
        c = np.array(cut)
        mid = c.mean(axis=0)
        u = np.cross(n, [1.0, 0.0, 0.0] if abs(n[0]) < 0.9 else [0.0, 1.0, 0.0])
        u /= np.linalg.norm(u)
        v = np.cross(n, u)
        c = c[np.argsort(np.arctan2((c - mid) @ v, (c - mid) @ u), kind="stable")]
        keep = [c[0]]
        for q in c[1:]:
            if np.linalg.norm(q - keep[-1]) > 10.0 ** -WELD_DECIMALS:
                keep.append(q)
        if len(keep) > 3 and np.linalg.norm(keep[0] - keep[-1]) < 10.0 ** -WELD_DECIMALS:
            keep.pop()
        if len(keep) >= 3:
            out.append({"pts": np.array(keep), "n": n, "bevel": bevel})
    return out


def weld(faces: list[dict]) -> tuple[np.ndarray, list[list[int]]]:
    """Shared vertices: the points, and one index loop per face (a loop under three long is a face welded away)."""
    key: dict[tuple, int] = {}
    pts: list[np.ndarray] = []
    loops: list[list[int]] = []
    for f in faces:
        loop: list[int] = []
        for p in f["pts"]:
            k = tuple(np.round(p, WELD_DECIMALS) + 0.0)
            if k not in key:
                key[k] = len(pts)
                pts.append(p)
            if not loop or loop[-1] != key[k]:
                loop.append(key[k])
        if len(loop) > 1 and loop[0] == loop[-1]:
            loop.pop()
        loops.append(loop)
    return np.array(pts), loops


def is_closed(loops: list[list[int]]) -> bool:
    """Every edge is used once in each direction: a closed, consistently wound surface."""
    edges: dict[tuple[int, int], int] = {}
    for loop in loops:
        if len(loop) < 3:
            continue
        for i, a in enumerate(loop):
            e = (a, loop[(i + 1) % len(loop)])
            edges[e] = edges.get(e, 0) + 1
    return bool(edges) and all(n == 1 and edges.get((b, a)) == 1 for (a, b), n in edges.items())


def bevel(faces: list[dict], rng: np.random.Generator, width: float) -> list[dict]:
    """Cut every edge, then every corner, with a flat bevel plane of uneven width (now and then a chipped edge)."""
    if width <= 0.0:
        return faces
    pts, loops = weld(faces)
    edges: dict[tuple[int, int], list[int]] = {}
    vfaces: dict[int, list[int]] = {}
    for fi, loop in enumerate(loops):
        for i, a in enumerate(loop):
            b = loop[(i + 1) % len(loop)]
            edges.setdefault((min(a, b), max(a, b)), []).append(fi)
            vfaces.setdefault(a, []).append(fi)
    out = faces
    for (a, _b), fs in edges.items():
        if len(fs) != 2:
            continue
        n = faces[fs[0]]["n"] + faces[fs[1]]["n"]
        ln = float(np.linalg.norm(n))
        if ln < 0.35 or ln > 1.94:                   # knife edges are left to the corner cuts; near-flat joins need none
            continue
        n = n / ln
        w = width * rng.uniform(0.5, 1.5) * (2.0 if rng.random() < 0.08 else 1.0)
        out = clip(out, n, float(pts[a] @ n) - w * float(np.sqrt(max(1e-3, 1.0 - (ln / 2.0) ** 2))), True)
    for v, fs in vfaces.items():
        if len(fs) < 3:
            continue
        n = np.sum([faces[fi]["n"] for fi in fs], axis=0)
        n = n / np.linalg.norm(n)
        out = clip(out, n, float(pts[v] @ n) - width * rng.uniform(0.9, 2.0), True)
    return out


def block(rng: np.random.Generator, half: np.ndarray, planes: int, cut: tuple[float, float], bevel_w: float,
          jointed: bool = False) -> list[dict]:
    """One bevelled block inside a box of the given half-extents, centred on the origin. Jointed blocks keep the box's
    flat top and bottom (their bed) and are cut by near-upright planes only."""
    for _ in range(RETRIES):
        f = box(half * 1.02)
        i = np.arange(planes) + 0.5
        y = 1.0 - 2.0 * i / planes
        r = np.sqrt(1.0 - y * y)
        a = i * 2.399963 + rng.uniform(0.0, 2.0 * np.pi)
        d = np.stack([r * np.cos(a), y, r * np.sin(a)], axis=1) + rng.normal(scale=0.2 if jointed else 0.28, size=(planes, 3))
        if jointed:
            d[:, 1] *= 0.25
        d /= np.linalg.norm(d, axis=1)[:, None]
        for n in d:
            f = clip(f, n, float(np.sqrt(((half * n) ** 2).sum())) * rng.uniform(*cut))
        f = bevel(f, rng, bevel_w * float(np.mean(half)))
        if is_closed(weld(f)[1]):
            return f
    return box(half)                                 # a plain box is always closed; reached only if every draw degenerates


def rot_y(a: float) -> np.ndarray:
    c, s = np.cos(a), np.sin(a)
    return np.array([[c, 0.0, s], [0.0, 1.0, 0.0], [-s, 0.0, c]])


def tilt(ax: float, az: float) -> np.ndarray:
    cx, sx, cz, sz = np.cos(ax), np.sin(ax), np.cos(az), np.sin(az)
    return np.array([[1.0, 0.0, 0.0], [0.0, cx, -sx], [0.0, sx, cx]]) @ np.array([[cz, -sz, 0.0], [sz, cz, 0.0], [0.0, 0.0, 1.0]])


def place(faces: list[dict], rot: np.ndarray, at: np.ndarray | float) -> list[dict]:
    return [{**f, "pts": f["pts"] @ rot.T + at, "n": rot @ f["n"]} for f in faces]


def draw_blocks(p: Profile, rng: np.random.Generator) -> list[list[dict]]:
    """The blocks of one rock in its own unscaled frame, the main block first."""
    axes = np.array(p.axes)

    def count() -> int:
        return int(rng.integers(p.planes[0], p.planes[1] + 1))

    if p.form == FORM_PATCH:
        n = int(rng.integers(p.stones[0], p.stones[1] + 1))
        out = []
        for i in range(n):                           # a jittered spiral spreads stones over the disc with a few overlaps
            r = 0.5 * 0.85 * np.sqrt((i + 0.5) / n)
            a = i * 2.399963 + rng.uniform(-0.4, 0.4)
            half = axes * (1 + rng.uniform(-p.axis_jitter, p.axis_jitter, 3)) * rng.uniform(0.04, 0.075)
            b = place(block(rng, half, count(), p.cut_depth, 0.0), rot_y(rng.uniform(0.0, 2.0 * np.pi)), 0.0)
            low = min(float(f["pts"][:, 1].min()) for f in b)
            out.append(place(b, np.eye(3), np.array([r * np.cos(a), -low - 0.3 * half[1], r * np.sin(a)])))
        return out
    if p.form == FORM_BEDS:
        frame = tilt(rng.normal() * 0.14, rng.normal() * 0.14) @ rot_y(rng.uniform(0.0, 2.0 * np.pi))
        layers = int(rng.integers(p.layers[0], p.layers[1] + 1))
        out, y, span = [], 0.0, np.array([axes[0], axes[2]])
        for li in range(layers):
            th = axes[1] * rng.uniform(0.65, 1.35)
            nb = int(rng.integers(1, 4)) if li < layers - 1 else int(rng.integers(1, 3))
            bounds = np.concatenate([[-span[0]], np.sort(rng.uniform(-1.0, 1.0, nb - 1)) * span[0] * 0.6, [span[0]]])
            shift = rng.normal(scale=0.08, size=2)
            for bi in range(nb):
                x0, x1 = bounds[bi], bounds[bi + 1]
                wide = rng.uniform(0.95, 1.08, 2)
                deep, turn, slide = rng.uniform(0.7, 1.0), rng.normal() * 0.12, rng.normal() * 0.1
                if x1 - x0 < 0.25 * span[0]:
                    continue
                half = np.array([(x1 - x0) / 2 * wide[0], th * (0.85 + 0.25 * (wide[1] - 0.95) / 0.13), span[1] * deep])
                at = np.array([(x0 + x1) / 2 + shift[0], y + th, shift[1] + slide * span[1]])
                out.append(place(block(rng, half, count(), p.cut_depth, p.bevel, True), frame @ rot_y(turn), frame @ at))
            y += th * 2 * rng.uniform(0.82, 0.95)
            span = span * rng.uniform(0.62, 0.92, 2)
        return out
    half = axes * (1 + rng.uniform(-p.axis_jitter, p.axis_jitter, 3))
    rot = rot_y(rng.uniform(0.0, 2.0 * np.pi)) @ tilt(rng.normal() * 0.18, rng.normal() * 0.18)
    out = [place(block(rng, half, count(), p.cut_depth, p.bevel), rot, 0.0)]
    if p.form == FORM_CLUSTER:
        for _ in range(int(rng.integers(0, 3))):
            h2 = half * rng.uniform(0.35, 0.6) * (1 + rng.uniform(-0.2, 0.2, 3))
            a = rng.uniform(0.0, 2.0 * np.pi)
            at = np.array([np.cos(a) * half[0] * 0.85, -half[1] + h2[1] * 0.7, np.sin(a) * half[2] * 0.85])
            lean = rot_y(rng.uniform(0.0, 2.0 * np.pi)) @ tilt(rng.normal() * 0.25, rng.normal() * 0.25)
            out.append(place(block(rng, h2, count(), p.cut_depth, p.bevel * 1.4), lean, at))
    return out


def cut_base(blocks: list[list[dict]], base_flat: float) -> tuple[list[list[dict]], float]:
    """Cut the blocks at a flat base plane. A block the cut leaves as a thin plate on the ground is dropped, and the
    base is then found again from the blocks left, so the rock always stands on its base (never floats above it)."""
    keep = list(blocks)
    for _ in range(RETRIES):
        lo = min(float(f["pts"][:, 1].min()) for b in keep for f in b)
        hi = max(float(f["pts"][:, 1].max()) for b in keep for f in b)
        base_y = lo + base_flat * (hi - lo)
        cut, standing, spare = [], [], None
        for b in keep:
            b_lo = min(float(f["pts"][:, 1].min()) for f in b)
            b_hi = max(float(f["pts"][:, 1].max()) for f in b)
            if b_hi <= base_y + 1e-6:
                continue
            c = clip(b, DOWN, -base_y) if b_lo < base_y else b
            if len(c) < 4 or not is_closed(weld(c)[1]):
                continue
            if b_lo < base_y and (b_hi - base_y < MIN_STANDING * (b_hi - b_lo) or b_hi - base_y < MIN_RISE * (hi - base_y)):
                if spare is None or b_hi > spare[0]:
                    spare = (b_hi, b)
                continue
            cut.append(c)
            standing.append(b)
        if not cut and spare is not None:            # every block was a plate: keep the tallest
            standing = [spare[1]]
            continue
        if len(standing) == len(keep):
            return cut, base_y
        keep = standing                              # plates were dropped: find the base again without them
    return cut, base_y


def mesh_blocks(blocks: list[list[dict]], wear_band: float, rng: np.random.Generator, base_y: float
                ) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Vertices, triangles, edge wear and crevice depth for the blocks, each block its own closed piece.

    A plain face gets its rim (worn, shared with its neighbours) and an inset ring and centre of its own (clean, and
    with the face's own normal, so the face shades flat). Bevel faces are worn all over. With no wear band (gravel)
    faces are plain fans and carry a light even wear."""
    verts: list[np.ndarray] = []
    tris: list[tuple[int, int, int]] = []
    wear: list[float] = []
    owner: list[int] = []
    groups: list[tuple[list[int], list[int]]] = []
    for bi, b in enumerate(blocks):
        pts, loops = weld(b)
        base = len(verts)
        size = float(np.ptp(pts, axis=0).mean())
        verts.extend(pts)
        wear.extend([1.0 if wear_band > 0.0 else 0.3] * len(pts))
        for f, loop in zip(b, loops):
            if len(loop) < 3:
                continue
            ground = f["n"][1] < -0.999 and abs(float(f["pts"][0][1]) - base_y) < 1e-6
            if f["bevel"] or wear_band <= 0.0 or ground:
                for i in range(1, len(loop) - 1):
                    tris.append((base + loop[0], base + loop[i], base + loop[i + 1]))
                continue
            q = pts[loop]
            c = q.mean(axis=0)
            k = min(0.45, wear_band * size / max(float(np.linalg.norm(q - c, axis=1).mean()), 1e-6))
            inner = len(verts)
            verts.extend(c + (q - c) * (1.0 - k))
            verts.append(c)
            wear.extend([0.0] * (len(loop) + 1))
            centre = inner + len(loop)
            groups.append(([base + i for i in loop], list(range(inner, centre + 1))))
            for i in range(len(loop)):
                j = (i + 1) % len(loop)
                a, b2, ia, ib = base + loop[i], base + loop[j], inner + i, inner + j
                tris += [(a, b2, ib), (a, ib, ia), (ia, ib, centre)]
        owner.extend([bi] * (len(verts) - base))
    v = np.array(verts)
    own = np.array(owner)
    crev = np.zeros(len(v))
    for bi, b in enumerate(blocks):
        sel = own != bi
        depth = np.full(int(sel.sum()), np.inf)
        for f in b:
            depth = np.minimum(depth, float(f["pts"][0] @ f["n"]) - v[sel] @ f["n"])
        crev[sel] = np.maximum(crev[sel], np.maximum(depth, 0.0))
    crev = np.clip(crev / (CREVICE_DEPTH * float(np.ptp(v, axis=0).max())), 0.0, 1.0)
    for rim, middle in groups:                       # a face's middle is dark only if its whole rim is buried
        crev[middle] = crev[rim].min()
    w = np.array(wear) * (1.0 - crev) * rng.uniform(0.55, 1.0, len(v))
    return v, np.array(tris, dtype=np.int64), w, crev


def support_hull(points: np.ndarray, base_y: float) -> tuple[np.ndarray, np.ndarray]:
    """A convex solid round the points: a box cut by the support plane of each of 20 fixed directions, flat at the base."""
    lo, hi = points.min(axis=0), points.max(axis=0)
    mid = (lo + hi) / 2
    size = float((hi - lo).max())
    f = place(box((hi - lo) / 2 + 0.004 * size), np.eye(3), mid)
    k = 0
    for x in (-1, 0, 1):
        for y in (-1, 0, 1):
            for z in (-1, 0, 1):
                if abs(x) + abs(y) + abs(z) < 2:
                    continue
                n = np.array([x, y, z], float)
                n /= np.linalg.norm(n)
                k += 1                               # each plane stands off a little, each by a different amount, so no
                f = clip(f, n, float((points @ n).max()) + size * 0.002 * (1.0 + 0.37 * k))   # cut lands on a corner
    f = clip(f, DOWN, -base_y)
    pts, loops = weld(f)
    tris = [(loop[0], loop[i], loop[i + 1]) for loop in loops if len(loop) >= 3 for i in range(1, len(loop) - 1)]
    used = np.unique(np.array(tris))
    remap = np.full(len(pts), -1)
    remap[used] = np.arange(len(used))
    return pts[used], remap[np.array(tris, dtype=np.int64)]
