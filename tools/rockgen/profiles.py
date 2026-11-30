"""Class profiles for the rock generator: size range, triangle budget, shaping parameters.

All sizes are metres. "Bounding size" is the largest extent of the finished mesh's bounding box (for the gravel patch,
the largest horizontal extent). Budgets count the visible mesh's triangles; the collision hull (-convcol) has its own.
"""
from __future__ import annotations

from dataclasses import dataclass

# Palette roles (docs/palette.md). The import script gives each the shared role material.
ROLE_MAIN = "floor_rock"
ROLE_LIGHT = "floor_rock_light"
ROLE_BLACK = "floor_rock_black"
ROLE_WEIGHTS = ((ROLE_MAIN, 0.70), (ROLE_LIGHT, 0.20), (ROLE_BLACK, 0.10))

FLAT_TOLERANCE = 1e-4        # every base vertex sits within this of the base plane
CONVCOL_LEVEL = 2            # icosphere subdivision of the collision hull
CONVCOL_BUDGET = 400         # triangles allowed in a -convcol node

GRAVEL_BUDGET = 1600
COBBLE_BUDGET = 1500
BOULDER_BUDGET = 6000
OUTCROP_BUDGET = 6000
MONOLITH_BUDGET = 6000


@dataclass(frozen=True)
class Profile:
    name: str
    class_id: int                       # seed mixing, so classes never share a stream
    size_min: float
    size_max: float
    budget: int                         # triangles
    level: int                          # icosphere subdivision (20 * 4**level triangles)
    burial: float                       # the base sits this far below the origin plane
    axes: tuple[float, float, float]    # blob half-extent ratios x, y, z (y is height) before random variation
    axis_jitter: float                  # +- fraction applied to each axis
    noise_amp: float                    # displacement as a fraction of the radius
    noise_freq: float                   # lattice cells across the blob
    ridged_prob: float                  # chance a variant uses ridged (fractured) noise rather than rounded fractal
    cuts: tuple[int, int]               # planar fracture cuts, min..max
    cut_depth: tuple[float, float]      # cut plane distance as a fraction of the support, min..max
    base_flat: float                    # the base plane's height as a fraction of the rock's height above its lowest point
    convcol: bool
    stones: tuple[int, int] = (0, 0)    # gravel only: stones per patch
    stone_level: int = 1                # gravel only: subdivision of each stone

    @property
    def triangles_per_mesh(self) -> int:
        return 20 * 4 ** self.level


PROFILES: dict[str, Profile] = {
    "gravel": Profile("gravel", 1, 1.0, 2.0, GRAVEL_BUDGET, 1, 0.01, (1.0, 0.45, 0.8), 0.25, 0.18, 2.0, 0.0,
                      (0, 1), (0.7, 0.9), 0.30, False, stones=(14, 18), stone_level=1),
    "cobbles": Profile("cobbles", 2, 0.2, 0.6, COBBLE_BUDGET, 3, 0.03, (1.0, 0.6, 0.8), 0.25, 0.20, 2.5, 0.2,
                       (0, 2), (0.7, 0.9), 0.15, False),
    "boulders": Profile("boulders", 3, 1.0, 4.0, BOULDER_BUDGET, 4, 0.15, (1.0, 0.75, 0.85), 0.25, 0.22, 2.5, 0.5,
                        (2, 4), (0.6, 0.85), 0.12, True),
    "outcrops": Profile("outcrops", 4, 5.0, 15.0, OUTCROP_BUDGET, 4, 1.2, (1.0, 0.45, 0.7), 0.3, 0.25, 3.0, 0.8,
                        (3, 6), (0.55, 0.8), 0.20, True),
    # 6 to 12 m rocks made at that scale: flatter and broader than outcrops, buried deeper so only the top shows.
    "monoliths": Profile("monoliths", 5, 6.0, 12.0, MONOLITH_BUDGET, 4, 2.0, (1.0, 0.38, 0.8), 0.3, 0.22, 2.5, 0.6,
                         (3, 5), (0.6, 0.85), 0.18, True),
}
