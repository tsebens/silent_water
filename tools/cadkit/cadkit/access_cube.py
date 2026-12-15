"""The shared access cube's baked plinth, for the sites that stand a `dry_cube` on one (#2452).

The plinth is a baked structure (`structure.py build access_cube_plinth`; assets/models/facilities/dry_cube/plinth),
in the cube's frame: the cube's centre at x = z = 0, y up from the seabed. A site script keeps its own plinth box
as massing for its checks and instances the baked one with `plinth`; it never exports a plinth of its own.
"""
from __future__ import annotations

from cadkit.library import REPO
from cadkit.solids import bbox_mm, expect, read_glb
from cadkit.tscn import Scene, Xform

PLINTH_SCENE = "res://assets/models/facilities/dry_cube/plinth/access_cube_plinth.tscn"
PLINTH_GLB = REPO / "assets/models/facilities/dry_cube/plinth/access_cube_plinth.glb"
PLINTH_FIT = 60.0     # how far (mm) the baked plinth's bounds may differ from a site's massing box


def plinth(sc: Scene, massing, cx_m: float, cz_m: float, parent: str = "Exterior", name: str = "CubePlinth") -> int:
    """Instance the baked plinth under the cube at (cx_m, cz_m), after checking it stands where the site's
    `massing` box (mm, site frame) does; it may go deeper under the seabed. Returns its triangle count."""
    built = read_glb(PLINTH_GLB)
    m0, m1 = bbox_mm(massing)
    off = (cx_m * 1000.0, 0.0, cz_m * 1000.0)
    for ax, axis in enumerate("xyz"):
        b0, b1 = built["bounds"][0][ax] * 1000.0 + off[ax], built["bounds"][1][ax] * 1000.0 + off[ax]
        lo_ok = b0 <= m0[ax] + PLINTH_FIT if ax == 1 else abs(b0 - m0[ax]) <= PLINTH_FIT
        expect(lo_ok and abs(b1 - m1[ax]) <= PLINTH_FIT,
               f"the baked access cube plinth spans {b0:.0f}..{b1:.0f} mm in {axis}; the site's cube_plinth spans "
               f"{m0[ax]:.0f}..{m1[ax]:.0f}: the program's plinth and the baked one disagree "
               "(structure.py build access_cube_plinth)")
    sc.node(name, parent=parent, instance=PLINTH_SCENE, props={"transform": Xform(origin=(cx_m, 0.0, cz_m))})
    return sum(built["surfaces"].values())
