"""scout_hull_shell: the scout's outer hull (concept #2086; program assets/models/vehicles/scout/program.yaml, M29.1 and M29.13).

A smooth-shaded `hull_metal` body lofted through the program's profile stations (a superellipse section at each: level top
line, steeply dropping underside to a deep rounded belly, a narrow tail set high), with the seats the components mount to
cut into it, each at its interface frame from the program: the dome ring, the roof hatch insert, the module plate, the two
thruster pods and the stern duct. The safety-orange bands (`control_interface` for now; a dedicated hull accent role is a
separate Decision) are thin skins over the program's `plates.band_z` ranges, and the belly hatch is a flush round hatch
(#2004 is not built, so only its seam ring, `trim_black`). No plates, seams or fastener wells yet.

The body is one closed solid: the interior is its own still scene, so nothing is hollowed here.
Frame (the program's, metres in the scene, millimetres here): bow toward -Z, +X starboard, Y up, origin at the envelope centre.
"""
import json
import math

import build123d as bd
import yaml

from cadkit.library import REPO, note, out_dir, res, write_entry
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb
from cadkit.tscn import Scene

SLUG, GROUP = "scout_hull_shell", "vehicles"
USES: list[str] = []
PROGRAM = REPO / "assets/models/vehicles/scout/program.yaml"
TRIANGLE_BUDGET = 10000                      # the shell alone; room is left for plates and components

SEG = 36                                     # points round a section
BAND_T = 6.0                                 # an orange band stands this far proud of the hull
SEAM_W, SEAM_D = 14.0, 8.0                   # the belly hatch's seam ring: width, depth (flush with the hull)
SEAT_IN, SEAT_OUT = 350.0, 60.0              # a seat's pocket reaches this far inward and outward of its frame
POD_IN = 700.0                               # the pods' frames float off the hull (the underside is narrow at their height): reach in to it
SEAT_MARGIN = 20.0                           # a seat's pocket is this much wider than the component


def load() -> dict:
    return yaml.safe_load(PROGRAM.read_text())


def mm(v) -> tuple[float, float, float]:
    return tuple(1000.0 * float(c) for c in v)


def section(z: float, top: float, bot: float, hw: float, n: float, grow: float) -> bd.Wire:
    """A superellipse section in the plane at `z`, grown outward by `grow` all round."""
    cy, ry, rx = (top + bot) / 2, (top - bot) / 2 + grow, hw + grow
    pts = []
    for i in range(SEG):
        t = 2 * math.pi * i / SEG
        c, s = math.cos(t), math.sin(t)
        pts.append((rx * math.copysign(abs(c) ** (2 / n), c), cy + ry * math.copysign(abs(s) ** (2 / n), s), z))
    return bd.Wire([bd.Edge.make_spline([bd.Vector(*p) for p in pts], periodic=True)])


_HULLS: dict = {}


def hull(p: dict, grow: float = 0.0) -> bd.Shape:
    if grow not in _HULLS:
        _HULLS[grow] = _hull(p, grow)
    return _HULLS[grow]


def _hull(p: dict, grow: float) -> bd.Shape:
    n = float(p["envelope"]["section_exponent"])
    wires = []
    for st in p["profile"].values():
        z, top, bot, hw = (1000.0 * float(v) for v in st)
        wires.append(section(z, top, bot, hw, n, grow))
    return bd.Solid.make_loft(wires)


def frame_solid(shape: bd.Shape, pos, axis) -> bd.Shape:
    """Move a shape built along +Z at the origin to `pos`, its +Z turned onto `axis`."""
    ax = bd.Vector(*axis).normalized()
    z = bd.Vector(0, 0, 1)
    dot = max(-1.0, min(1.0, z.dot(ax)))
    if dot > 0.9999:
        rot = bd.Location()
    elif dot < -0.9999:
        rot = bd.Location((0, 0, 0), (0, 180, 0))
    else:
        a = z.cross(ax)
        rot = bd.Location((0, 0, 0), (a.X, a.Y, a.Z), math.degrees(math.acos(dot)))
    return shape.moved(rot).moved(bd.Location(tuple(pos)))


def cyl(d: float, out: float = SEAT_OUT, inn: float = SEAT_IN) -> bd.Shape:
    """A pocket's cutter along the frame's +Z (outward): SEAT_IN behind the frame's plane, `out` in front of it."""
    return at(bd.Cylinder(d / 2, inn + out, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)), 0, 0, -inn)


def seats(p: dict) -> dict[str, dict]:
    """Every seat's interface frame (position, outward axis, cutter) in mm; the program is the authority."""
    out = {}
    d = p["dome"]
    out["dome_ring"] = {"pos": mm(d["ring_centre"]), "axis": tuple(d["ring_axis"]),
                        "cutter": cyl(1000 * d["diameter_m"] + SEAT_MARGIN, 1200.0)}
    h = p["hatches"]
    out["roof_insert"] = {"pos": mm(h["roof_hatch"]), "axis": tuple(h["roof_axis"]),
                          "cutter": cyl(1000 * h["collar_diameter_m"])}
    m = p["module_plate"]
    side = 1000 * (m["size_m"] + 2 * m["frame_m"]) + SEAT_MARGIN
    out["module_plate"] = {"pos": mm(m["centre"]), "axis": tuple(m["axis"]),
                           "cutter": at(bd.Box(side, side, SEAT_IN + SEAT_OUT, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)), 0, 0, -SEAT_IN)}
    pods = p["pods"]
    for k in ("pod_port", "pod_starboard"):
        pos = mm(pods[k])
        out[k] = {"pos": pos, "axis": (-1.0 if pos[0] < 0 else 1.0, 0.0, 0.0),
                  "cutter": cyl(1000 * pods["diameter_m"] + SEAT_MARGIN, SEAT_OUT, POD_IN)}
    sd = p["stern_duct"]
    out["stern_duct"] = {"pos": mm(sd["centre"]), "axis": tuple(sd["axis"]),
                         "cutter": cyl(1000 * sd["outer_diameter_m"] + SEAT_MARGIN)}
    return out


def parts(p: dict) -> tuple[bd.Shape, bd.Shape, bd.Shape, dict]:
    """(hull body with seats cut, bands, belly hatch seam ring, seats)."""
    body = hull(p)
    ss = seats(p)
    for k, s in ss.items():
        cutter = frame_solid(s["cutter"], s["pos"], s["axis"])
        s["removed_mm3"] = (hull(p) & cutter).volume        # what the pocket takes from the hull (a volume difference of the whole body is too noisy)
        body = body - cutter
    # Bands: a thin skin, the grown hull cut to the band's z range, less the hull itself.
    grown = hull(p, BAND_T)
    bands = None
    for z0, z1 in p["plates"]["band_z"]:
        slab = at(bd.Box(6000, 6000, 1000 * (z1 - z0), align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)), 0, 0, 1000 * z0)
        b = (grown & slab) - hull(p)
        bands = b if bands is None else bands + b
    # Belly hatch seam: an annulus ground into the underside on the centreline, flush with it.
    hz = p["hatches"]
    pos = mm(hz["belly_hatch"])
    r = 1000 * hz["diameter_m"] / 2
    ring = bd.Cylinder(r + SEAM_W, 1500, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.CENTER)) \
        - bd.Cylinder(r, 1500, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.CENTER))
    ring = frame_solid(ring, (pos[0], -1750.0, pos[2]), (0, 1, 0))      # axis along Y, from the underside up to y -1000
    seam = ring & body                                                  # the skin of the hull inside the ring's cylinder
    inner = hull(p, -SEAM_D)
    seam = seam - inner                                                 # only SEAM_D deep from the surface
    body = body - seam
    return body, bands, seam, ss


def checks(p: dict, body: bd.Shape, bands: bd.Shape, seam: bd.Shape, ss: dict) -> None:
    env = p["envelope"]
    lo, hi = bbox_mm(body)
    length, width, height = hi[2] - lo[2], hi[0] - lo[0], hi[1] - lo[1]
    expect(7500 <= length <= 8500, f"length {length:.0f} mm; the arc allows 7.5 to 8.5 m")
    expect(2700 <= width <= 3300, f"width {width:.0f} mm; the arc allows 2.7 to 3.3 m")
    bh = 1000 * env["belly_height_m"]
    # The arc's 2.6 to 3.0 m predates decision #2183 (taller hull, M29.13): the program's 4.6 m is the authority.
    expect(bh - 200 <= height <= bh + 200, f"belly height {height:.0f} mm; the program says {bh:.0f} (4.4 to 4.8 m)")
    expect(abs(hi[1] - 1000 * env["top_y_m"]) < 60, f"top line {hi[1]:.0f} mm; the program's is {1000 * env['top_y_m']:.0f}")
    expect(abs(lo[1] - 1000 * env["belly_y_m"]) < 60, f"belly bottom {lo[1]:.0f} mm; the program's is {1000 * env['belly_y_m']:.0f}")
    tail = 1000 * float(list(p["profile"].values())[-1][2])          # tail's lowest point (stern station's bottom)
    expect(tail > lo[1] + 1000, f"tail bottom {tail:.0f} mm is not above the belly bottom {lo[1]:.0f} mm")
    ring_hi = 1000 * float(p["profile"]["s7"][1])
    expect(ring_hi < hi[1], "the tail's top sits below the level top line")
    hatch = mm(p["hatches"]["belly_hatch"])
    dome = mm(p["dome"]["ring_centre"])
    expect(hatch[0] == 0.0, "belly hatch on the centreline")
    gap = math.dist((hatch[0], hatch[2]), (dome[0], dome[2])) - 1000 * p["hatches"]["diameter_m"] / 2 - 1000 * p["dome"]["diameter_m"] / 2
    expect(gap > 0, f"belly hatch overlaps the dome ring seat by {-gap:.0f} mm in plan")
    for k, s in ss.items():
        expect(s["removed_mm3"] > 1e5, f"seat {k} cuts nothing from the hull: it is not inside the shell")
    sb = bbox_mm(seam)
    expect(sb[0][2] > dome[2] + 1000 * p["dome"]["diameter_m"] / 2 - 1, "belly hatch seam clear of the dome ring seat")
    expect(seam.volume > 1e4, "the belly hatch seam ring is on the hull")
    expect(bands.volume > 1e4, "the bands are on the hull")


def cameras() -> list[dict]:
    return [
        {"name": "three_quarter_front_right", "pos": [11.0, 4.0, -13.0], "look_at": [0.0, 0.2, 0.0], "fov": 40.0, "light": "sea", "reach": 40.0},
        {"name": "side", "pos": [18.0, 0.0, 0.0], "look_at": [0.0, 0.0, 0.0], "ortho": 10.0, "light": "sea", "reach": 40.0},
        {"name": "from_below", "pos": [7.0, -11.0, -9.0], "look_at": [0.0, -0.5, 0.0], "fov": 40.0, "light": "sea", "reach": 40.0},
    ]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    p = load()
    body, bands, seam, ss = parts(p)
    checks(p, body, bands, seam, ss)
    solids = [Solid(body, "hull_metal", shading="smooth", crease_deg=50.0),
              Solid(bands, "control_interface"),
              Solid(seam, "trim_black")]
    rep = export_solids_glb(solids, d / f"{SLUG}.glb", "ScoutHullShell", smooth_tol_mm=1.0, smooth_ang=0.3)
    expect(rep["triangles"] <= TRIANGLE_BUDGET, f"{rep['triangles']} triangles; the shell stays at or under {TRIANGLE_BUDGET}")
    s = Scene("ScoutHullShell")
    s.node("Shell", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cameras(), indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
    write_entry(GROUP, SLUG, {
        "kind": "element", "summary": "The scout's outer hull: lofted body, orange bands, belly hatch seam, seats for the dome, roof insert, module plate, pods and stern duct.",
        "tags": ["vehicle", "scout", "hull", "exterior"], "scene": res(d / f"{SLUG}.tscn"),
        "mount": "placed once at the envelope centre of the scout frame (origin at the envelope centre, bow -Z, +X starboard, Y up); components mount to its seats",
        "program": "assets/models/vehicles/scout/program.yaml",
        "bbox_m": rep["bbox_m"], "triangles": rep["triangles"],
        "seats": {k: {"position_m": [round(c / 1000.0, 4) for c in s["pos"]], "axis": [float(a) for a in s["axis"]]} for k, s in ss.items()},
        "belly_hatch": {"position_m": [round(c / 1000.0, 4) for c in mm(p["hatches"]["belly_hatch"])], "axis": [0.0, -1.0, 0.0],
                        "diameter_m": p["hatches"]["diameter_m"], "note": "flush; #2004 is not built, so only its seam ring"},
        "frame": "the program's: bow -Z, +X starboard, Y up, origin at the envelope centre"})
    return {"slug": SLUG, "triangles": rep["triangles"]}
