"""Soft-ground height fields for the terrain layers (M33.3, #2330): mud, sand and gravel.

A soft layer is built in metres, as a diver sees it: a calm surface that carries a few distinct, soft forms at 5 to 50 cm
(animal mounds with their burrow openings, pits, small holes in clusters, wandering trails), never an even grain.
Everything is periodic on the tile, and uses plain float arithmetic on numpy's PCG64 stream (no FFT, no threads), so the
same seed gives the same bytes.

`mud(rng, size)` returns a `SoftMaps`: the height in metres, the 0..1 detail (tone) map, and the roughness map as a
variation about 0.5 (the terrain material holds each layer's roughness level).
"""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np

# Metres of ground one texture repeat covers (terrain.gdshader's detail_scale_m).
TILE_M = 4.0


@dataclass
class SoftMaps:
    height_m: np.ndarray
    detail: np.ndarray
    roughness: np.ndarray | None


def blur(a: np.ndarray, sigma_px: float) -> np.ndarray:
    """Periodic Gaussian blur, separable, by shifted sums."""
    if sigma_px <= 0.05:
        return a.copy()
    r = max(1, int(np.ceil(sigma_px * 3.0)))
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma_px) ** 2)
    k /= k.sum()
    out = a
    for axis in (0, 1):
        acc = np.zeros_like(out)
        for i, w in enumerate(k):
            acc += w * np.roll(out, i - r, axis=axis)
        out = acc
    return out


def _value_noise(rng: np.random.Generator, size: int, cells: int) -> np.ndarray:
    lattice = rng.random((cells, cells))
    coord = np.arange(size) * (cells / size)
    i0 = np.floor(coord).astype(int)
    f = coord - i0
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0)
    i0 %= cells
    i1 = (i0 + 1) % cells
    fy, fx = f[:, None], f[None, :]
    return ((lattice[np.ix_(i0, i0)] * (1 - fx) + lattice[np.ix_(i0, i1)] * fx) * (1 - fy)
            + (lattice[np.ix_(i1, i0)] * (1 - fx) + lattice[np.ix_(i1, i1)] * fx) * fy)


def soft_noise(rng: np.random.Generator, size: int, cells: int, octaves: int = 3, gain: float = 0.5) -> np.ndarray:
    """Periodic fractal value noise, centred: roughly -1..1."""
    total = np.zeros((size, size))
    amp, norm = 1.0, 0.0
    for _ in range(octaves):
        total += amp * _value_noise(rng, size, cells)
        norm += amp
        amp *= gain
        cells *= 2
    return (total / norm - 0.5) * 2.0


def scatter(rng: np.random.Generator, count: int, min_dist: float, tries: int = 40) -> np.ndarray:
    """Up to `count` points in the unit square, no two closer than `min_dist` on the torus (dart throwing)."""
    pts: list[tuple[float, float]] = []
    for _ in range(count * tries):
        if len(pts) >= count:
            break
        p = rng.random(2)
        ok = True
        for q in pts:
            d = np.abs(p - q)
            d = np.minimum(d, 1.0 - d)
            if d[0] * d[0] + d[1] * d[1] < min_dist * min_dist:
                ok = False
                break
        if ok:
            pts.append((float(p[0]), float(p[1])))
    return np.array(pts).reshape(-1, 2)


def _window(size: int, cx: float, cy: float, radius_px: float):
    """Wrapped index arrays and pixel offsets from (cx, cy) for the square window around a stamp."""
    r = int(np.ceil(radius_px)) + 1
    r = min(r, size // 2 - 1)
    x0, y0 = int(np.floor(cx)), int(np.floor(cy))
    xs = np.arange(x0 - r, x0 + r + 1)
    ys = np.arange(y0 - r, y0 + r + 1)
    dx = (xs - cx)[None, :]
    dy = (ys - cy)[:, None]
    return np.ix_(ys % size, xs % size), dx, dy


def stamp_add(field: np.ndarray, cx: float, cy: float, radius_px: float, fn) -> None:
    """field += fn(dx, dy) over the window; fn takes pixel offsets and returns the window's values."""
    idx, dx, dy = _window(field.shape[0], cx, cy, radius_px)
    field[idx] += fn(dx, dy)


def stamp_max(field: np.ndarray, cx: float, cy: float, radius_px: float, fn) -> None:
    idx, dx, dy = _window(field.shape[0], cx, cy, radius_px)
    field[idx] = np.maximum(field[idx], fn(dx, dy))


def _bump(t: np.ndarray, sharp: float = 1.0) -> np.ndarray:
    """1 at t = 0 falling smoothly to 0 at t >= 1."""
    return (0.5 + 0.5 * np.cos(np.pi * np.clip(t, 0.0, 1.0))) ** sharp


def _lobed_radius(dx: np.ndarray, dy: np.ndarray, rng: np.random.Generator, stretch: float, wobble: float) -> np.ndarray:
    """Distance from the centre in an irregular outline: stretched along a random axis and gently lobed."""
    ang = rng.random() * np.pi
    c, s = np.cos(ang), np.sin(ang)
    u = (c * dx + s * dy) / stretch
    v = (-s * dx + c * dy) * stretch
    theta = np.arctan2(v, u)
    lobes = 1.0 + wobble * (np.sin(2.0 * theta + rng.random() * 6.28) * 0.6 + np.sin(3.0 * theta + rng.random() * 6.28) * 0.4)
    return np.hypot(u, v) / lobes


def _trail(rng: np.random.Generator, size: int, length_px: float, step_px: float, turn: float) -> np.ndarray:
    """A wandering path as an (n, 2) array of pixel positions (unwrapped; the stamps wrap)."""
    n = int(length_px / step_px)
    pos = rng.random(2) * size
    heading = rng.random() * 2.0 * np.pi
    curve = 0.0
    out = np.empty((n, 2))
    for i in range(n):
        curve = 0.94 * curve + turn * (rng.random() - 0.5)
        heading += curve
        pos = pos + step_px * np.array([np.cos(heading), np.sin(heading)])
        out[i] = pos
    return out


def mud(rng: np.random.Generator, size: int) -> SoftMaps:
    """Deep, fine mud: a smooth silt surface worked by animals. No ripples (mud is cohesive and does not form them).

    In order of what a diver reads first: burrow mounds (low cones, most with an opening near the top and a little spoil
    on the flank), shallow pits, small burrow holes in loose clusters, and a few wandering trails; all on slow swells.
    """
    px = size / TILE_M  # pixels per metre
    h = np.zeros((size, size))
    holes = np.zeros((size, size))   # 0..1 mask of openings: dark and rough
    fresh = np.zeros((size, size))   # 0..1 mask of recently worked sediment: smoother

    # Slow swells, a few centimetres over a metre or two, and a faint lumpiness at a hand's width.
    h += 0.016 * soft_noise(rng, size, 2, 2)
    h += 0.002 * soft_noise(rng, size, 14, 2)

    # A large, low dome or two: the old, slumped mound of a big burrower, 40 to 50 cm across.
    for bx, by in scatter(rng, 2, 0.35):
        radius = (0.19 + 0.07 * rng.random()) * px
        height = 0.03 + 0.02 * rng.random()
        seed_state = rng.integers(0, 2 ** 31)

        def dome(dx, dy, radius=radius, height=height, seed_state=seed_state):
            r = _lobed_radius(dx, dy, np.random.Generator(np.random.PCG64(int(seed_state))), 1.2, 0.18)
            return height * _bump(r / radius, 1.1)
        stamp_add(h, bx * size, by * size, radius * 1.6, dome)

    # Burrow mounds: one every two square metres or so, 8 to 18 cm across and 1 to 3 cm high.
    mounds = scatter(rng, 9, 0.14)
    for mx, my in mounds:
        radius = (0.04 + 0.05 * rng.random()) * px
        height = (0.012 + 0.02 * rng.random()) * (radius / (0.09 * px)) ** 0.5
        stretch = 1.0 + 0.25 * rng.random()
        seed_state = rng.integers(0, 2 ** 31)
        cx, cy = mx * size, my * size

        def mound(dx, dy, radius=radius, height=height, stretch=stretch, seed_state=seed_state):
            r = _lobed_radius(dx, dy, np.random.Generator(np.random.PCG64(int(seed_state))), stretch, 0.12)
            return height * _bump(r / radius, 1.2)
        stamp_add(h, cx, cy, radius * 1.5, mound)
        stamp_max(fresh, cx, cy, radius * 1.5, lambda dx, dy, radius=radius: _bump(np.hypot(dx, dy) / (radius * 1.2)))
        if rng.random() < 0.7:
            # The opening: a funnel 2 to 4 cm across, just off the top.
            off = (rng.random(2) - 0.5) * radius * 0.7
            hole_r = (0.010 + 0.010 * rng.random()) * px
            depth = 0.012 + 0.012 * rng.random()
            stamp_add(h, cx + off[0], cy + off[1], hole_r * 2.5,
                      lambda dx, dy, hole_r=hole_r, depth=depth: -depth * np.exp(-(np.hypot(dx, dy) / hole_r) ** 2))
            stamp_max(holes, cx + off[0], cy + off[1], hole_r * 2.0,
                      lambda dx, dy, hole_r=hole_r: np.exp(-(np.hypot(dx, dy) / (hole_r * 0.8)) ** 2))
            # Spoil: a few pellets of pushed-out sediment down one flank.
            side = rng.random() * 2.0 * np.pi
            for _ in range(int(4 + 8 * rng.random())):
                a = side + (rng.random() - 0.5) * 1.6
                d = radius * (0.25 + 0.55 * rng.random())
                pr = (0.005 + 0.007 * rng.random()) * px
                ph = 0.003 + 0.004 * rng.random()
                stamp_add(h, cx + np.cos(a) * d, cy + np.sin(a) * d, pr * 1.2,
                          lambda dx, dy, pr=pr, ph=ph: ph * _bump(np.hypot(dx, dy) / pr, 0.8))

    # Shallow feeding pits, 8 to 20 cm across, with a faint raised rim.
    for qx, qy in scatter(rng, 9, 0.16):
        radius = (0.04 + 0.06 * rng.random()) * px
        depth = 0.008 + 0.014 * rng.random()
        seed_state = rng.integers(0, 2 ** 31)

        def pit(dx, dy, radius=radius, depth=depth, seed_state=seed_state):
            r = _lobed_radius(dx, dy, np.random.Generator(np.random.PCG64(int(seed_state))), 1.15, 0.15) / radius
            rim = np.exp(-((r - 1.05) / 0.3) ** 2)
            return -depth * _bump(r, 1.2) + 0.22 * depth * rim
        stamp_add(h, qx * size, qy * size, radius * 2.0, pit)

    # Small burrow holes, 1 to 2 cm, in loose clusters of a few with strays between.
    centres = scatter(rng, 9, 0.2)
    spots: list[tuple[float, float]] = []
    for _ in range(12):
        # Strays, some as a pair a few centimetres apart (the two ends of one burrow).
        p = rng.random(2)
        spots.append((float(p[0]), float(p[1])))
        if rng.random() < 0.5:
            o = rng.normal(0.0, 0.012, 2)
            spots.append((float(p[0] + o[0]), float(p[1] + o[1])))
    for sx, sy in centres:
        for _ in range(int(3 + 6 * rng.random())):
            o = rng.normal(0.0, 0.04, 2)
            spots.append((sx + o[0], sy + o[1]))
    for sx, sy in spots:
        hole_r = (0.004 + 0.006 * rng.random()) * px
        depth = 0.005 + 0.006 * rng.random()
        stamp_add(h, sx * size, sy * size, hole_r * 3.5,
                  lambda dx, dy, hole_r=hole_r, depth=depth: -depth * np.exp(-(np.hypot(dx, dy) / hole_r) ** 2)
                  + 0.3 * depth * np.exp(-((np.hypot(dx, dy) / hole_r - 1.7) / 0.7) ** 2))
        stamp_max(holes, sx * size, sy * size, hole_r * 2.0,
                  lambda dx, dy, hole_r=hole_r: np.exp(-(np.hypot(dx, dy) / (hole_r * 0.8)) ** 2))

    # Trails: a few wandering furrows, 2 to 4 cm wide and a few millimetres deep, with low levees.
    trail = np.zeros((size, size))
    for _ in range(4):
        width = (0.008 + 0.010 * rng.random()) * px
        for x, y in _trail(rng, size, (1.5 + 2.5 * rng.random()) * px, width * 0.5, 0.022):
            stamp_max(trail, x, y, width * 2.5, lambda dx, dy, width=width: np.exp(-(np.hypot(dx, dy) / width) ** 2))
    levee = blur(trail, 0.014 * px) - trail * 0.55
    h += -0.003 * trail + 0.002 * np.clip(levee, 0.0, 1.0)

    # Everything sits under a film of settled silt: round it off.
    h = blur(h, 0.004 * px)

    # Tone: slow blotches of lighter and darker silt, a little light on the worked mounds, dark in the openings.
    blotch = soft_noise(rng, size, 3, 3)
    relief = np.clip((h - blur(h, 0.03 * px)) / 0.008, -1.0, 1.0)
    detail = 0.5 + 0.22 * blotch + 0.05 * relief + 0.03 * fresh - 0.22 * holes
    # Roughness, as a variation about 0.5 (the material holds the layer's level): smoother where freshly worked or
    # pooled in the lows, rough in the openings. Slow and masked; never fine noise.
    low = np.clip(-(h - blur(h, 0.08 * px)) / 0.01, 0.0, 1.0)
    rough = 0.5 + 0.07 * soft_noise(rng, size, 5, 2) - 0.10 * fresh - 0.08 * low + 0.3 * holes
    return SoftMaps(h, np.clip(detail, 0.0, 1.0), np.clip(rough, 0.0, 1.0))


def _ripples(phase: np.ndarray, skew: float) -> np.ndarray:
    """A ripple profile, 0..1, from a phase in cycles: a gentle upstream face, a steeper lee, narrow crests, wide troughs."""
    theta = 2.0 * np.pi * phase
    v = 0.5 + 0.5 * np.sin(theta + skew * np.sin(theta))
    return v ** 1.2


def sand(rng: np.random.Generator, size: int) -> SoftMaps:
    """Fine sand: low current ripples, about 13 cm from crest to crest and a centimetre high, running across the tile.

    Unlike mud, sand is ordered and directional. The ripples wander (their phase is warped), fork where two fields of
    slightly different spacing meet, and fade in and out in patches, so they never read as a regular stripe. Animals
    mark it far less than mud: a few holes, a mound or two and one trail.
    """
    px = size / TILE_M
    ys, xs = np.mgrid[0:size, 0:size] / size
    w1 = soft_noise(rng, size, 3, 3)
    w2 = soft_noise(rng, size, 2, 2)
    w3 = soft_noise(rng, size, 4, 2)
    # Whole numbers of cycles across the tile keep it periodic: 30 and 34 crests over 4 m (13 and 12 cm apart).
    field_a = _ripples(30.0 * xs + 3.0 * ys + 2.6 * w1 + 0.9 * w2, 0.35)
    field_b = _ripples(34.0 * xs + 2.0 * ys + 2.6 * w1 - 1.0 * w3, 0.35)
    # Where one field hands over to the other, crests fork and merge.
    mix = np.clip(soft_noise(rng, size, 2, 2) * 3.0 + 0.5, 0.0, 1.0)
    ripple = field_a * (1.0 - mix) + field_b * mix
    # Patches of stronger and fainter ripples.
    patch = np.clip(soft_noise(rng, size, 3, 2) * 2.2 + 0.5, 0.0, 1.0)
    amp = 0.008 * (0.12 + 0.88 * patch ** 1.5)
    h = 0.008 * soft_noise(rng, size, 2, 2) + amp * (ripple - 0.4)
    holes = np.zeros((size, size))

    # A little animal work: two low mounds, a dozen small holes and one trail.
    for mx, my in scatter(rng, 2, 0.3):
        radius = (0.05 + 0.04 * rng.random()) * px
        height = 0.012 + 0.01 * rng.random()
        stamp_add(h, mx * size, my * size, radius * 1.2,
                  lambda dx, dy, radius=radius, height=height: height * _bump(np.hypot(dx, dy) / radius, 1.2))
    for _ in range(12):
        sx, sy = rng.random(2)
        hole_r = (0.004 + 0.005 * rng.random()) * px
        depth = 0.004 + 0.005 * rng.random()
        stamp_add(h, sx * size, sy * size, hole_r * 3.5,
                  lambda dx, dy, hole_r=hole_r, depth=depth: -depth * np.exp(-(np.hypot(dx, dy) / hole_r) ** 2)
                  + 0.3 * depth * np.exp(-((np.hypot(dx, dy) / hole_r - 1.7) / 0.7) ** 2))
        stamp_max(holes, sx * size, sy * size, hole_r * 2.0,
                  lambda dx, dy, hole_r=hole_r: np.exp(-(np.hypot(dx, dy) / (hole_r * 0.8)) ** 2))
    trail = np.zeros((size, size))
    width = 0.012 * px
    for x, y in _trail(rng, size, 3.0 * px, width * 0.5, 0.02):
        stamp_max(trail, x, y, width * 2.5, lambda dx, dy: np.exp(-(np.hypot(dx, dy) / width) ** 2))
    h += -0.003 * trail

    h = blur(h, 0.005 * px)
    # Grain: sand is granular where silt is smooth, but only just.
    h += 0.00025 * (rng.random((size, size)) - 0.5)

    # Tone: slow blotches, with darker fines settled in the troughs. Roughness: coarse grains on the crests, fines below.
    crest = np.clip((h - blur(h, 0.04 * px)) / 0.005, -1.0, 1.0)
    detail = 0.5 + 0.2 * soft_noise(rng, size, 3, 3) + 0.07 * crest - 0.2 * holes
    rough = 0.5 + 0.05 * soft_noise(rng, size, 5, 2) + 0.06 * crest + 0.2 * holes
    return SoftMaps(h, np.clip(detail, 0.0, 1.0), np.clip(rough, 0.0, 1.0))


def _stones(rng: np.random.Generator, height: np.ndarray, tone: np.ndarray, cover: np.ndarray, cells: int,
            r_lo_m: float, r_hi_m: float, keep: float) -> None:
    """One size pass of rounded stones, one candidate per cell of a jittered cells x cells grid (so they tile and are
    spread evenly; where two overlap the higher one shows). A stone is kept more often where `cover` is high. Each is a low dome with a lobed outline, standing about a
    third of its radius proud of the silt; where it is the highest thing it also sets `tone` to its own grey."""
    size = height.shape[0]
    px = size / TILE_M
    cell = size / cells
    for cy in range(cells):
        for cx in range(cells):
            jx, jy, pick, rr, proud, grey = rng.random(6)
            x = (cx + jx) * cell
            y = (cy + jy) * cell
            stretch = 1.0 + 0.35 * rng.random()
            seeds = rng.random(3)
            if pick > keep * cover[int(y) % size, int(x) % size]:
                continue
            radius = (r_lo_m + (r_hi_m - r_lo_m) * rr * rr) * px
            top = radius / px * (0.3 + 0.25 * proud)
            idx, dx, dy = _window(size, x, y, radius * 1.5)
            ang = seeds[0] * np.pi
            c, sn = np.cos(ang), np.sin(ang)
            u = (c * dx + sn * dy) / stretch
            v = (-sn * dx + c * dy) * stretch
            theta = np.arctan2(v, u)
            lobes = 1.0 + 0.12 * np.sin(2.0 * theta + seeds[1] * 6.28) + 0.08 * np.sin(3.0 * theta + seeds[2] * 6.28)
            t = np.hypot(u, v) / (radius * lobes)
            dome = top * np.clip(1.0 - t * t, 0.0, 1.0) ** 0.6
            win = height[idx]
            higher = dome > win
            height[idx] = np.where(higher, dome, win)
            tone[idx] = np.where(higher, grey - 0.5, tone[idx])


def gravel(rng: np.random.Generator, size: int) -> SoftMaps:
    """Gravel: separate rounded stones in three sizes (cobbles to 6 cm, pebbles, grit), partly buried in silt.

    The stones are distinct forms with silt between them, never touching plates. They gather in patches and thin out
    where silt has settled over them, so the layer reads as stony ground and not as an even grain. Each stone has its
    own grey; the silt between is darker and a little rougher.
    """
    px = size / TILE_M
    cover = np.clip(soft_noise(rng, size, 3, 3) * 1.5 + 1.0, 0.0, 1.0)
    stones = np.zeros((size, size))
    tone = np.zeros((size, size))
    _stones(rng, stones, tone, cover, 16, 0.03, 0.06, 0.6)
    _stones(rng, stones, tone, cover, 64, 0.013, 0.028, 0.9)
    _stones(rng, stones, tone, cover, 150, 0.006, 0.012, 0.95)
    # Silt settles between and over the lower stones: it fills to a level that rises where cover is thin.
    silt = 0.0008 + 0.006 * (1.0 - cover) + 0.0015 * soft_noise(rng, size, 6, 2)
    is_stone = np.clip((stones - silt) / 0.0015, 0.0, 1.0)
    h = np.maximum(stones, silt)
    h = blur(h, 0.7) + 0.008 * soft_noise(rng, size, 2, 2)
    h += 0.0003 * (rng.random((size, size)) - 0.5)
    is_stone = blur(is_stone, 0.7)
    tone = blur(tone, 0.7)

    detail = 0.42 + 0.1 * soft_noise(rng, size, 3, 3) + is_stone * (0.12 + 0.3 * tone)
    rough = 0.55 + 0.04 * soft_noise(rng, size, 5, 2) - is_stone * (0.1 + 0.1 * tone)
    return SoftMaps(h, np.clip(detail, 0.0, 1.0), np.clip(rough, 0.0, 1.0))


def normal_from_height_m(height_m: np.ndarray, relief: float = 1.0) -> np.ndarray:
    """Unit tangent-space normals (+X right, +Y up the image) from a periodic height in metres; `relief` scales slopes."""
    scale = height_m.shape[0] / TILE_M * relief
    dx = (np.roll(height_m, -1, axis=1) - np.roll(height_m, 1, axis=1)) * 0.5 * scale
    dy = (np.roll(height_m, 1, axis=0) - np.roll(height_m, -1, axis=0)) * 0.5 * scale
    n = np.stack([-dx, -dy, np.ones_like(height_m)], -1)
    return n / np.linalg.norm(n, axis=-1, keepdims=True)
