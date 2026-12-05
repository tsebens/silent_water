"""scout_dome: the scout's cockpit dome: a hemisphere of clear acrylic seated in a steel ring (M29.3, #2096; concept #2086).

A component of the scout (docs/asset_process.md, section 3 rule 4). Sized from `assets/models/vehicles/scout/program.yaml`
(`dome` and `seats`), which is read here so the numbers have one source.
Frame: the ring's centre at the origin, the ring's plane at Z=0, the bubble bulging toward -Z (out through the glass, the
ring's axis), Y up, X starboard. The parent places it by that frame: ring centre -> `dome.ring_centre`, axis -> `ring_axis`.
The glass is a shell of outer radius `dome.diameter_m / 2`; the ring is a flat steel annulus around its rim, wider than
the glass so nothing is coplanar. Static; no script. Parameters in millimetres.
"""
import json
import math

import build123d as bd
import yaml

from cadkit.library import REPO, entry, note, out_dir, res, write_entry
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb
from cadkit.tscn import Scene

SLUG, GROUP = "scout_dome", "vehicles"
USES: list[str] = []
PROGRAM = REPO / "assets" / "models" / "vehicles" / "scout" / "program.yaml"
WORKHORSE = REPO / "assets" / "models" / "vehicles" / "sub_interior" / "program.yaml"

_P = yaml.safe_load(PROGRAM.read_text())
GLASS_R = float(_P["dome"]["diameter_m"]) * 500.0        # outer radius of the acrylic
GLASS_T = 40.0                                           # acrylic thickness
CENTRE_BELOW_EYE = float(_P["dome"]["centre_below_eye_m"]) * 1000.0
EYE_HEIGHT = float(_P["seats"]["eye_height_m"]) * 1000.0
SEAT_X = [abs(float(_P["seats"][k][0])) * 1000.0 for k in ("seat_port", "seat_starboard")]
RING_W = 140.0                                           # radial width of the steel ring
RING_BACK, RING_FRONT = 70.0, 60.0                       # ring depth behind (+Z) and in front of (-Z) its plane
OPENING_MIN = 1900.0                                     # two seats side by side
HEAD_CLEARANCE = 150.0                                   # glass above the seated eye, at least
SEGMENTS_ANG = 0.11                                      # tessellation angle (rad): about 57 segments round

RING_OUTER_R = GLASS_R + 20.0
RING_INNER_R = RING_OUTER_R - RING_W
BUDGET = 20000


def glass_solid() -> Solid:
    outer = bd.Sphere(GLASS_R)
    shell = outer - bd.Sphere(GLASS_R - GLASS_T)
    half = bd.Pos(0, 0, -GLASS_R) * bd.Box(4 * GLASS_R, 4 * GLASS_R, 2 * GLASS_R)     # Z from -2R..0
    return Solid(shell & half, "glass", shading="smooth", crease_deg=60.0)


def ring_solid() -> Solid:
    """A flat annulus: a collar with its lip chamfered, its plane (Z=0) inside it."""
    body = bd.Cylinder(RING_OUTER_R, RING_BACK + RING_FRONT, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN))
    body = body - bd.Cylinder(RING_INNER_R, RING_BACK + RING_FRONT, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN))
    body = bd.chamfer(body.edges().filter_by(bd.GeomType.CIRCLE).group_by(bd.Axis.Z)[0], 12.0)
    return Solid(at(body, 0, 0, -RING_FRONT), "hull_metal")


def _clip(shape: bd.Shape, x0: float, x1: float, y0: float, y1: float, z0: float = -5000.0, z1: float = 5000.0):
    box = bd.Pos((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2) * bd.Box(x1 - x0, y1 - y0, z1 - z0)
    return shape & box


def checks(glass: Solid, ring: Solid) -> dict:
    glo, ghi = bbox_mm(glass.shape)
    rlo, rhi = bbox_mm(ring.shape)
    # The clear opening: probe the ring along the horizontal diameter, on its plane; the starboard half's inner face.
    probe = _clip(ring.shape, 0.0, 5000.0, -5.0, 5.0, -1.0, 1.0)
    plo, _ = bbox_mm(probe)
    opening = 2 * plo[0]
    expect(opening >= OPENING_MIN, f"clear opening {opening:.0f} mm must seat two side by side (at least {OPENING_MIN:.0f})")
    expect(abs(opening - 2 * RING_INNER_R) < 2.0, f"measured opening {opening:.1f} mm vs ring inner diameter {2 * RING_INNER_R:.1f}")
    expect(abs(rhi[0] - RING_OUTER_R) < 1.0 and abs(rlo[0] + RING_OUTER_R) < 1.0, "ring is centred on the origin")
    expect(abs(rlo[2] + RING_FRONT) < 0.1 and abs(rhi[2] - RING_BACK) < 0.1, "ring straddles its plane Z=0 as built")
    # The bubble: a hemisphere bulging toward -Z, its rim seated in the ring.
    expect(abs(glo[2] + GLASS_R) < 1.0 and ghi[2] <= 0.01, f"the bubble spans Z -{GLASS_R:.0f}..0; got {glo[2]:.1f}..{ghi[2]:.1f}")
    expect(abs(ghi[0] - GLASS_R) < 1.0 and abs(ghi[1] - GLASS_R) < 1.0, "the bubble's rim is the glass radius")
    expect(ghi[0] < RING_OUTER_R and ghi[0] > RING_INNER_R, "the glass rim sits inside the ring's width")
    # Eye height: the seated eye is CENTRE_BELOW_EYE above the ring centre, so the cockpit floor is the workhorse's
    # eye_height below it. Probe the glass over each seat for its top.
    wh = yaml.safe_load(WORKHORSE.read_text())["dome"]
    expect(abs(wh["eye_height_m"] * 1000.0 - EYE_HEIGHT) < 0.5, "the scout seats use the workhorse's seated eye height")
    expect(abs(wh["centre_below_eye_m"] * 1000.0 - CENTRE_BELOW_EYE) < 0.5, "the scout dome centres as the workhorse's")
    eye_y = CENTRE_BELOW_EYE
    floor_y = eye_y - EYE_HEIGHT
    lowest_clear = 1e9
    for sx in SEAT_X:
        col = _clip(glass.shape, sx - 5.0, sx + 5.0, -5.0, 5000.0)
        _, chi = bbox_mm(col)
        lowest_clear = min(lowest_clear, chi[1] - eye_y)
        expect(chi[1] - eye_y >= HEAD_CLEARANCE, f"glass over the seat at x={sx:.0f} is {chi[1] - eye_y:.0f} mm above the eye; need {HEAD_CLEARANCE:.0f}")
    expect(ghi[1] - floor_y >= EYE_HEIGHT + HEAD_CLEARANCE, "the dome's rise over the floor clears a seated head")
    return {"opening_mm": opening, "head_clear_mm": lowest_clear, "floor_y": floor_y}


def _review(d) -> None:
    r = GLASS_R / 1000.0
    cams = [
        {"name": "front", "pos": [0.0, 0.0, -4.2], "look_at": [0.0, 0.0, 0.0], "fov": 40.0},
        {"name": "three_quarter", "pos": [-2.6, 1.6, -3.0], "look_at": [0.0, 0.0, -0.4], "fov": 40.0},
        {"name": "side", "pos": [4.0, 0.0, -r / 2], "look_at": [0.0, 0.0, -r / 2], "fov": 40.0},
        {"name": "inside", "pos": [0.0, CENTRE_BELOW_EYE / 1000.0, 1.4], "look_at": [0.0, 0.0, -r], "fov": 70.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    for n in (".gdignore", "cameras.json"):
        note(review / n)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    glass, ring = glass_solid(), ring_solid()
    m = checks(glass, ring)
    rep = export_solids_glb([glass, ring], d / f"{SLUG}.glb", "ScoutDome", ang=SEGMENTS_ANG)
    tris = rep["triangles"]
    expect(tris <= BUDGET, f"{tris} triangles; vehicles budget {BUDGET}")
    s = Scene("ScoutDome", script=None)
    s.node("Dome", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "Scout cockpit dome: a hemisphere of clear acrylic (glass role, as wide as the program's dome) seated in a flat steel ring "
                   "(hull_metal). A component of the scout hull; the parent places it by the ring's frame. Static; no script. "
                   "The clear opening seats two side by side; the seated eye is 0.1 m above the ring centre.",
        "tags": ["scout", "dome", "cockpit", "glass", "ring", "vehicle", "static"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [2 * RING_OUTER_R, 2 * RING_OUTER_R],
        "stand_out_mm": GLASS_R,
        "mount": "ring centre at the origin, ring plane at Z=0, the bubble bulging toward -Z (the ring's axis, out through the glass); Y up, X starboard",
        "interface": {
            "ring_centre_mm": [0.0, 0.0, 0.0],
            "ring_axis": [0.0, 0.0, -1.0],
            "ring_outer_diameter_mm": round(2 * RING_OUTER_R, 1),
            "clear_opening_mm": round(m["opening_mm"], 1),
            "glass_radius_mm": GLASS_R,
            "seated_eye_above_centre_mm": CENTRE_BELOW_EYE,
            "floor_below_centre_mm": round(-m["floor_y"], 1),
            "head_clearance_mm": round(m["head_clear_mm"], 1),
            "ring_depth_mm": [RING_FRONT, RING_BACK],
            "program": "assets/models/vehicles/scout/program.yaml (dome, seats)",
        },
        "uses": USES,
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
