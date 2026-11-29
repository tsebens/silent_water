"""Layout rules from Tristan (2026-11-28, #981): where the players start, and the apex's territory.

- Start point: a random cell among the shallowest few percent of the map, so a dive drops onto seabed quickly
  instead of falling through an empty water column.
- Apex territory: seeded at a random cell among the deepest few percent, then flooded *upward*: water rises
  from the seed, and cells join in the order the rising level reaches them, connectivity respected. The
  territory is the first `area_frac` of the map to flood. It follows depth, not distance: it fills a pit,
  spills over the rim, and spreads along the deep ground, never up into the shallows unless it has to.
  This is a priority flood (the same algorithm as basin filling) seeded at one cell.
- Gate: at least `min_station_share` of the stations inside the territory (a difficulty knob: easy low, hard
  high), and the start point outside it.
"""
from __future__ import annotations
from dataclasses import dataclass, field
import heapq
import numpy as np
from .grid import MapPreset


@dataclass
class LayoutRules:
    start_shallowest_frac: float = 0.03    # start among the shallowest 3% of cells
    apex_deepest_frac: float = 0.05        # territory seed among the deepest 5%
    area_frac: float = 0.35                # the territory covers this share of the map
    min_station_share: float = 0.6         # share of stations that must be inside (difficulty knob)
    edge_margin_m: float = 150.0


@dataclass
class Layout:
    ok: bool
    start: tuple                           # world x, z, y
    apex_seed: tuple
    territory: np.ndarray                  # bool mask
    level: float                           # the flood level the territory reached (world y)
    station_share: float
    reasons: list[str] = field(default_factory=list)


def _pick(h: np.ndarray, preset: MapPreset, mask: np.ndarray, rng: np.random.Generator) -> tuple[int, int]:
    js, iss = np.nonzero(mask)
    k = int(rng.integers(len(js)))
    return int(js[k]), int(iss[k])


def flood_territory(h: np.ndarray, seed_ji: tuple[int, int], n_cells: int) -> tuple[np.ndarray, float]:
    """Cells in the order a level rising from the seed reaches them; the first n_cells form the territory."""
    nz, nx = h.shape
    done = np.zeros(h.shape, dtype=bool)
    out = np.zeros(h.shape, dtype=bool)
    j0, i0 = seed_ji
    heap = [(float(h[j0, i0]), j0, i0)]
    done[j0, i0] = True
    count = 0
    level = float(h[j0, i0])
    while heap and count < n_cells:
        lv, j, i = heapq.heappop(heap)
        level = max(level, lv)
        out[j, i] = True
        count += 1
        for dj in (-1, 0, 1):
            for di in (-1, 0, 1):
                jj, ii = j + dj, i + di
                if 0 <= jj < nz and 0 <= ii < nx and not done[jj, ii]:
                    done[jj, ii] = True
                    heapq.heappush(heap, (max(float(h[jj, ii]), level), jj, ii))
    return out, level


def territory_and_start(h: np.ndarray, preset: MapPreset, seed: int, rules: LayoutRules = LayoutRules()):
    """Start point, apex seed, territory mask and flood level. Depends only on the terrain and the seed, so it
    runs before placement and placement can aim stations into the territory."""
    rng = np.random.default_rng(seed + 7177)
    nz, nx = h.shape
    jj, ii = np.mgrid[0:nz, 0:nx]
    inner = np.minimum.reduce([ii, nx - 1 - ii, jj, nz - 1 - jj]) * preset.cell_m >= rules.edge_margin_m
    vals = h[inner]
    shallow = inner & (h >= np.quantile(vals, 1.0 - rules.start_shallowest_frac))
    deep = inner & (h <= np.quantile(vals, rules.apex_deepest_frac))
    x, z = preset.coords()
    sj, si = _pick(h, preset, shallow, rng)
    aj, ai = _pick(h, preset, deep, rng)
    terr, level = flood_territory(h, (aj, ai), int(rules.area_frac * h.size))
    return ((float(x[sj, si]), float(z[sj, si]), float(h[sj, si])), (sj, si),
            (float(x[aj, ai]), float(z[aj, ai]), float(h[aj, ai])), terr, level)


def check(h: np.ndarray, preset: MapPreset, placements: list, start, start_ji, apex, terr, level,
          rules: LayoutRules = LayoutRules()) -> Layout:
    nz, nx = h.shape
    inside = 0
    for p in placements:
        pj = int(round((p.z + preset.length_m / 2) / preset.cell_m))
        pi = int(round((p.x + preset.width_m / 2) / preset.cell_m))
        inside += bool(terr[min(max(pj, 0), nz - 1), min(max(pi, 0), nx - 1)])
    share = inside / max(len(placements), 1)
    reasons: list[str] = []
    if share < rules.min_station_share - 1e-9:
        reasons.append(f"territory holds {inside} of {len(placements)} stations ({share:.0%}), needs {rules.min_station_share:.0%}")
    if terr[start_ji]:
        reasons.append("start point is inside the apex territory")
    return Layout(not reasons, start, apex, terr, level, share, reasons)
