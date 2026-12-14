"""Scene nodes for a site's cables. A site's model builds no cable: it places cable glands and names the cables,
and the game lays them when the site is placed (`src/network/site_cables.gd`; docs/asset_process.md, 10.6).

- `link`: a cable between two glands.
- `lead`: a cable from a gland off the site, to the network. It runs to a marker and goes into the seabed there.
- `deck`: a flat top (a plinth) the cables rest on, so they cross it on top and drop off its edge.

Metres, in the site's frame.
"""
from __future__ import annotations

import math

from cadkit.tscn import Raw, Scene, Xform

LEAD_RUN_M = 7.0      # how far past its gland's straight exit a lead runs before it is under the seabed
CUBE_GLAND_TIP_M = 1.44 + 0.3528   # the access cube's glands: the plug's end, from the cube's centre along z (dry_cube.GLAND_Z + the plug)
LEAD_OUT_M = 2.5      # the straight exit and first bend out of a field gland, before the lead turns for the network


def link(s: Scene, cable: str, from_gland: str, to_gland: str) -> None:
    """The cable `cable` between two glands, each named by its path from the scene's root."""
    s.node(f"Cable_{cable}", props={"metadata/from": from_gland, "metadata/to": to_gland})


def lead_point(tip: tuple[float, float], axis: tuple[float, float], toward: tuple[float, float],
               run_m: float = LEAD_RUN_M) -> tuple[float, float]:
    """Where a lead from a gland (plug end `tip`, facing `axis`, both plan x, z) goes into the seabed on its way to
    `toward` (the program's next point off the site): out of the gland, then `run_m` toward that point."""
    n = math.hypot(*axis) or 1.0
    out = (tip[0] + axis[0] / n * LEAD_OUT_M, tip[1] + axis[1] / n * LEAD_OUT_M)
    d = (toward[0] - out[0], toward[1] - out[1])
    m = math.hypot(*d) or 1.0
    return (out[0] + d[0] / m * run_m, out[1] + d[1] / m * run_m)


def lead(s: Scene, cable: str, from_gland: str, tip: tuple[float, float], axis: tuple[float, float],
         toward: tuple[float, float], run_m: float = LEAD_RUN_M) -> tuple[float, float]:
    """The cable `cable` from a gland off the site toward `toward`. Returns where it goes under (plan x, z)."""
    x, z = lead_point(tip, axis, toward, run_m)
    s.node(f"Lead_{cable}", type_="Marker3D", props={"transform": Xform(origin=(x, 0.0, z))})
    link(s, cable, from_gland, f"Lead_{cable}")
    return (x, z)


def deck(s: Scene, name: str, x0: float, x1: float, z0: float, z1: float, top: float) -> None:
    """A flat top the site's cables rest on: the box's plan extents and its top height."""
    s.node(f"Deck_{name}", props={"transform": Xform(origin=((x0 + x1) / 2, top, (z0 + z1) / 2)),
                                  "metadata/size": Raw(f"Vector2({x1 - x0:.6g}, {z1 - z0:.6g})")})
