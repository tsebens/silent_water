"""Feature attractors (Tristan, 2026-11-28, #981): distance fields over the macro grid that placement can be
pulled toward, without the terrain knowing what a station is. Each field is metres to the nearest feature, or
inf where the map has none.

- cliff:  distance to the nearest cliff rim that starts less than `climb_m` above the cell. A rim is a cell
          with a drop of at least `drop_m` within `run_m` laterally (30 m within 6 m, about 79 degrees). The height condition means the foot of a
          cliff does not count the cliff behind it; it looks for another one.
- vent:   distance to the nearest sea vent. Vents are placed here on deep ground near faults and chasm floors
          (the generator had none); detail and decoration add the chimneys later.
- cave:   no caves in the generator yet, so the field is all inf.
- chasm:  distance to the nearest chasm or canyon (its footprint, from the generator's chasm curves).
"""
from __future__ import annotations
from dataclasses import dataclass, field
import numpy as np
from scipy import ndimage
from .grid import MapPreset, polyline_distance

FEATURES = ("cliff", "vent", "cave", "chasm")


@dataclass
class CliffRule:
    drop_m: float = 30.0         # Tristan, 2026-11-28: 30 m within 6 m (was 50 m within 5 m, which found none)
    run_m: float = 6.0           # the 10 m macro grid rounds this up to one cell
    climb_m: float = 5.0
    band_m: float = 5.0          # height step of the banded distance transform


@dataclass
class FeatureFields:
    fields: dict = field(default_factory=dict)   # name -> metres array
    vents: list = field(default_factory=list)    # (x, z, y)
    rims: np.ndarray | None = None

    def get(self, name: str) -> np.ndarray:
        return self.fields[name]


def cliff_rims(h: np.ndarray, cell: float, rule: CliffRule) -> np.ndarray:
    r = max(int(round(rule.run_m / cell)), 1)
    yy, xx = np.ogrid[-r:r + 1, -r:r + 1]
    disc = (xx * xx + yy * yy) <= r * r
    return (h - ndimage.minimum_filter(h, footprint=disc)) >= rule.drop_m


def cliff_distance(h: np.ndarray, cell: float, rims: np.ndarray, rule: CliffRule) -> np.ndarray:
    """Banded distance transform: for each height band, the distance to rims lower than that band's top; each
    cell reads the band for its own height plus climb_m. Tens of transforms on 47,000 cells: milliseconds each."""
    out = np.full(h.shape, np.inf)
    if not rims.any():
        return out
    lo = float(h.min())
    need = h + rule.climb_m                         # rims must start below this
    k_cell = np.floor((need - lo) / rule.band_m).astype(int)
    rim_h = np.where(rims, h, np.inf)
    for k in np.unique(k_cell):
        cutoff = lo + k * rule.band_m               # conservative: rims below the band's floor
        allowed = rim_h < cutoff
        if not allowed.any():
            continue
        dist = ndimage.distance_transform_edt(~allowed) * cell
        sel = k_cell == k
        out[sel] = dist[sel]
    return out


def place_vents(h: np.ndarray, preset: MapPreset, landforms: list, seed: int, n_range=(3, 7),
                deep_frac: float = 0.3, near_m: float = 120.0, spacing_m: float = 220.0) -> list:
    """Vents sit on deep ground close to faults and chasm floors, where the crust is broken."""
    rng = np.random.default_rng(seed + 4111)
    x, z = preset.coords()
    lines = [f.pts for f in landforms if f.kind in ("scarp", "chasm", "tributary") and len(f.pts) > 1]
    if not lines:
        return []
    near = np.min([polyline_distance(x, z, p)[0] for p in lines], axis=0) <= near_m
    deep = h <= np.quantile(h, deep_frac)
    js, iss = np.nonzero(near & deep)
    if len(js) == 0:
        return []
    order = rng.permutation(len(js))
    vents: list = []
    for k in order:
        j, i = js[k], iss[k]
        p = (float(x[j, i]), float(z[j, i]), float(h[j, i]))
        if all(np.hypot(p[0] - q[0], p[1] - q[1]) >= spacing_m for q in vents):
            vents.append(p)
        if len(vents) >= rng.integers(*n_range):
            break
    return vents


def point_distance(preset: MapPreset, pts: list) -> np.ndarray:
    x, z = preset.coords()
    if not pts:
        return np.full(x.shape, np.inf)
    return np.min([np.hypot(x - p[0], z - p[1]) for p in pts], axis=0)


def chasm_distance(preset: MapPreset, landforms: list) -> np.ndarray:
    x, z = preset.coords()
    chasms = [f for f in landforms if f.kind in ("chasm", "tributary")]
    if not chasms:
        return np.full(x.shape, np.inf)
    # The chasm's footprint: within about three quarters of its half-width of the centreline.
    return np.min([np.maximum(polyline_distance(x, z, f.pts)[0] - 0.75 * f.size, 0.0) for f in chasms], axis=0)


def compute(h: np.ndarray, preset: MapPreset, landforms: list, seed: int, rule: CliffRule = CliffRule()) -> FeatureFields:
    rims = cliff_rims(h, preset.cell_m, rule)
    vents = place_vents(h, preset, landforms, seed)
    f = FeatureFields(vents=vents, rims=rims)
    f.fields["cliff"] = cliff_distance(h, preset.cell_m, rims, rule)
    f.fields["vent"] = point_distance(preset, vents)
    f.fields["cave"] = np.full(h.shape, np.inf)
    f.fields["chasm"] = chasm_distance(preset, landforms)
    return f
