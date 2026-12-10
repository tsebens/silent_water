"""Class profiles for the rock generator: size range, triangle budget, shaping parameters.

All sizes are metres. "Bounding size" is the largest extent of the finished mesh's bounding box (for the gravel patch,
the largest horizontal extent). Budgets count the visible mesh's triangles; the collision hull (-convcol) has its own.
Rocks are faceted blocks (`facet.py`): `form` picks how a class arranges its blocks.
"""

from __future__ import annotations

from dataclasses import dataclass

# Palette roles (docs/palette.md). The import script gives each the shared role material.
ROLE_MAIN = "floor_rock"
ROLE_LIGHT = "floor_rock_light"
ROLE_BLACK = "floor_rock_black"
ROLE_WEIGHTS = ((ROLE_MAIN, 0.70), (ROLE_LIGHT, 0.20), (ROLE_BLACK, 0.10))

FLAT_TOLERANCE = 1e-4        # every base vertex sits within this of the base plane
CONVCOL_BUDGET = 400         # triangles allowed in a -convcol node
CRACK_SCALE_M = 32.0         # COLOR_0 alpha is the crack cell size in metres divided by this

GRAVEL_BUDGET = 1600
COBBLE_BUDGET = 1500
BOULDER_BUDGET = 6000
OUTCROP_BUDGET = 6000
MONOLITH_BUDGET = 6000

FORM_SINGLE = "single"       # one block
FORM_CLUSTER = "cluster"     # one block with up to two smaller blocks leaning on it
FORM_BEDS = "beds"           # beds of jointed blocks, stacked and tilted together
FORM_PATCH = "patch"         # many small plain stones scattered over a disc


@dataclass(frozen=True)
class Profile:
    name: str
    class_id: int                       # seed mixing, so classes never share a stream
    size_min: float
    size_max: float
    budget: int                         # triangles
    burial: float                       # the base sits this far below the origin plane
    form: str
    axes: tuple[float, float, float]    # block half-extent ratios x, y, z (y is height) before random variation
    axis_jitter: float                  # +- fraction applied to each axis
    planes: tuple[int, int]             # cutting planes per block, min..max
    cut_depth: tuple[float, float]      # cut plane distance as a fraction of the block's support, min..max
    bevel: float                        # bevel width as a fraction of the block's mean half-extent
    wear_band: float                    # width of the worn rim on each face, as a fraction of the block's size
    base_flat: float                    # the base plane's height as a fraction of the rock's height above its lowest point
    crack: float                        # crack cell size as a fraction of the rock's size; 0 for no cracks (COLOR_0 alpha)
    convcol: bool
    stones: tuple[int, int] = (0, 0)    # patch only: stones per patch
    layers: tuple[int, int] = (0, 0)    # beds only: beds per rock


PROFILES: dict[str, Profile] = {
    "gravel": Profile("gravel", 1, 1.0, 2.0, GRAVEL_BUDGET, 0.01, FORM_PATCH, (1.0, 0.45, 0.8), 0.25,
                      (6, 8), (0.7, 1.0), 0.0, 0.0, 0.30, 0.0, False, stones=(14, 18)),
    "cobbles": Profile("cobbles", 2, 0.2, 0.6, COBBLE_BUDGET, 0.03, FORM_SINGLE, (1.0, 0.6, 0.8), 0.25,
                       (6, 8), (0.7, 1.0), 0.06, 0.045, 0.15, 1.0, False),
    "boulders": Profile("boulders", 3, 1.0, 4.0, BOULDER_BUDGET, 0.15, FORM_CLUSTER, (1.0, 0.85, 0.85), 0.25,
                        (6, 9), (0.66, 1.0), 0.032, 0.045, 0.12, 0.9, True),
    "outcrops": Profile("outcrops", 4, 5.0, 15.0, OUTCROP_BUDGET, 1.2, FORM_BEDS, (1.0, 0.25, 0.7), 0.2,
                        (5, 7), (0.8, 1.0), 0.035, 0.045, 0.20, 0.55, True, layers=(2, 4)),
    # 6 to 12 m rocks made at that scale: flatter and broader than outcrops, buried deeper so only the top shows.
    "monoliths": Profile("monoliths", 5, 6.0, 12.0, MONOLITH_BUDGET, 2.0, FORM_BEDS, (1.0, 0.22, 0.8), 0.2,
                         (5, 7), (0.8, 1.0), 0.035, 0.045, 0.18, 0.55, True, layers=(2, 3)),
}
