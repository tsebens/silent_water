"""Hard-ground height fields for the terrain layers (M33.9, #2344): rock and cliff rock.

Bare rock in this game is the low ground between the decoration (rock faces and boulders are meshes laid on top), so
these layers are built like the soft ones (soft_ground.py): in metres, at 1024 px over 4 m, as broad forms with little
fine grain. Rock is a weathered pavement: smooth lumps of bedrock cut by a few soft joints, with silt settled in the lows.
Cliff rock is seen on steep ground through the side planes, so it is isotropic (no strata): larger, rougher lumps and
fractures, with a little silt caught in them. Neither has a roughness map; the layer's roughness is enough on rock.
"""
from __future__ import annotations

import numpy as np

from soft_ground import TILE_M, SoftMaps, blur, soft_noise


def cellular(rng: np.random.Generator, size: int, cells: int, warp: float = 0.0) -> tuple[np.ndarray, np.ndarray]:
    """Periodic Worley noise: distance to the nearest and second-nearest point, in cell units. `warp` (cells) bends the
    lookup by a slow periodic noise, so the edges wander instead of running straight."""
    pts = np.stack(np.meshgrid(np.arange(cells), np.arange(cells), indexing="ij"), -1) + rng.random((cells, cells, 2))
    ys, xs = np.mgrid[0:size, 0:size] * (cells / size)
    ys = ys + warp * soft_noise(rng, size, 4, 3)
    xs = xs + warp * soft_noise(rng, size, 4, 3)
    d1 = np.full((size, size), 9.0)
    d2 = np.full((size, size), 9.0)
    for oy in (-1, 0, 1):
        for ox in (-1, 0, 1):
            cy = np.floor(ys).astype(int) + oy
            cx = np.floor(xs).astype(int) + ox
            p = pts[cy % cells, cx % cells]
            d = np.hypot(ys - (p[..., 0] + cy - cy % cells), xs - (p[..., 1] + cx - cx % cells))
            closer = d < d1
            d2 = np.where(closer, d1, np.minimum(d2, d))
            d1 = np.where(closer, d, d1)
    return d1, d2


def _joints(rng: np.random.Generator, size: int, cells: int, width_m: float, depth_m: float, keep: float) -> np.ndarray:
    """A soft groove along the edges of a Worley pattern, cells x cells over the tile, present where a slow noise allows
    (so the joints run out and do not close into plates). Returns a negative height in metres."""
    px = size / TILE_M
    d1, d2 = cellular(rng, size, cells, 0.35)
    edge_m = (d2 - d1) * (TILE_M / cells) * 0.5
    groove = np.exp(-(edge_m / width_m) ** 2)
    fade = np.clip(soft_noise(rng, size, 3, 2) * 2.5 + keep, 0.0, 1.0)
    return -depth_m * blur(groove * fade, 0.006 * px)


def rock(rng: np.random.Generator, size: int) -> SoftMaps:
    """Weathered rock pavement: smooth lumps of bedrock, a few soft joints, silt settled in the lows."""
    px = size / TILE_M
    lumps = 0.06 * soft_noise(rng, size, 3, 3, 0.45) + 0.02 * soft_noise(rng, size, 8, 2)
    lumps += _joints(rng, size, 3, 0.02, 0.015, 0.2)
    lumps += _joints(rng, size, 6, 0.01, 0.006, -0.1)
    lumps += 0.002 * soft_noise(rng, size, 40, 2)
    # Silt fills the lows to a level that drifts across the tile.
    silt = np.percentile(lumps, 30) + 0.012 * soft_noise(rng, size, 2, 2)
    covered = np.clip((silt - lumps) / 0.004 + 0.5, 0.0, 1.0)
    h = blur(np.maximum(lumps, silt), 0.002 * px)
    h += 0.0002 * (rng.random((size, size)) - 0.5)
    covered = blur(covered, 0.003 * px)
    exposed = 1.0 - covered
    detail = 0.5 + exposed * (0.06 + 0.16 * soft_noise(rng, size, 5, 3)) - covered * 0.08 + 0.08 * soft_noise(rng, size, 2, 2)
    return SoftMaps(h, np.clip(detail, 0.0, 1.0), None)


def cliff_rock(rng: np.random.Generator, size: int) -> SoftMaps:
    """Cliff rock: rough, isotropic lumps and fractures, a little silt caught in them. No strata."""
    px = size / TILE_M
    ridged = 1.0 - np.abs(soft_noise(rng, size, 4, 3, 0.5))
    lumps = 0.07 * soft_noise(rng, size, 3, 3, 0.5) + 0.03 * ridged
    lumps += _joints(rng, size, 3, 0.025, 0.025, 0.4)
    lumps += _joints(rng, size, 7, 0.012, 0.008, 0.0)
    lumps += 0.003 * soft_noise(rng, size, 32, 2)
    h = blur(lumps, 0.002 * px)
    h += 0.0002 * (rng.random((size, size)) - 0.5)
    low = np.clip((blur(h, 0.05 * px) - h) / 0.01, 0.0, 1.0)
    detail = 0.5 + 0.18 * soft_noise(rng, size, 4, 3) + 0.06 * ridged - 0.12 * low
    return SoftMaps(h, np.clip(detail, 0.0, 1.0), None)
