"""scout_hull_shell: the scout's outer hull (concept #2086; program assets/models/vehicles/scout/program.yaml, M29.1 and M29.13).

A smooth-shaded `hull_metal` body lofted through the program's profile stations (a superellipse section at each: level top
line, steeply dropping underside to a deep rounded belly, a narrow tail set high), with the seats the components mount to
cut into it, each at its interface frame from the program: the dome ring, the roof hatch insert, the module plate, the two
thruster pods and the stern duct. The safety-orange bands (`control_interface` for now; a dedicated hull accent role is a
separate Decision) are thin skins over the program's `plates.band_z` ranges, and the belly hatch is a flush round hatch
(#2004 is not built, so only its seam ring, `trim_black`). The skin is divided into a few large panels by named seam
grooves (program `plates`: dome collar, roof edges, side bay rings, belly line, tail break, centreline), with short runs of
round recessed fastener wells at the tail break, the dome collar and the bay rings. Each seam is a thin slab or ring met with
the skin shell; each well a cylinder met with the skin shell, so the cuts are few and cheap.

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
LOFT_BETWEEN = 2                             # loft sections added between each pair of the program's stations
BAND_T = 6.0                                 # an orange band stands this far proud of the hull
SEAM_W, SEAM_D = 14.0, 8.0                   # the belly hatch's seam ring: width, depth (flush with the hull)
SEAT_IN, SEAT_OUT = 350.0, 60.0              # a seat's pocket reaches this far inward and outward of its frame
POD_IN = 700.0                               # the pods' frames float off the hull (the underside is narrow at their height): reach in to it
SEAT_MARGIN = 20.0                           # a seat's pocket is this much wider than the component
DOME_OUT = 1600.0                            # the dome seat reaches this far forward of its ring: past the bow, so the cowl ahead of the ring is open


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


def _pchip(xs: list[float], ys: list[float], x: float) -> float:
    """Monotone cubic through (xs, ys) at `x` (Fritsch-Carlson): smooth, and never beyond the values either side."""
    n = len(xs)
    h = [xs[i + 1] - xs[i] for i in range(n - 1)]
    d = [(ys[i + 1] - ys[i]) / h[i] for i in range(n - 1)]
    m = [d[0]]
    for i in range(1, n - 1):
        if d[i - 1] * d[i] <= 0:
            m.append(0.0)
        else:
            w1, w2 = 2 * h[i] + h[i - 1], h[i] + 2 * h[i - 1]
            m.append((w1 + w2) / (w1 / d[i - 1] + w2 / d[i]))
    m.append(d[-1])
    i = max(0, min(n - 2, sum(1 for v in xs[1:-1] if x >= v)))
    t = (x - xs[i]) / h[i]
    return ((2 * t ** 3 - 3 * t ** 2 + 1) * ys[i] + (t ** 3 - 2 * t ** 2 + t) * h[i] * m[i]
            + (-2 * t ** 3 + 3 * t ** 2) * ys[i + 1] + (t ** 3 - t ** 2) * h[i] * m[i + 1])


_STATIONS: list = []


def stations(p: dict) -> list[tuple[float, float, float, float]]:
    """The loft's sections (z, top, bottom, half width) in mm: the program's stations, with LOFT_BETWEEN more between each
    pair on a monotone curve. A loft through the program's few stations alone swings past them (the belly came out 60 mm
    below the keel); through these it stays inside the envelope."""
    if not _STATIONS:
        st = [tuple(1000.0 * float(v) for v in row) for row in p["profile"].values()]
        zs = [s[0] for s in st]
        cols = [[s[c] for s in st] for c in (1, 2, 3)]
        for a, b in zip(zs, zs[1:]):
            for k in range(LOFT_BETWEEN + 1):
                z = a + (b - a) * k / (LOFT_BETWEEN + 1)
                _STATIONS.append((z, *(_pchip(zs, col, z) for col in cols)))
        _STATIONS.append(st[-1])
    return _STATIONS


def _hull(p: dict, grow: float) -> bd.Shape:
    n = float(p["envelope"]["section_exponent"])
    return bd.Solid.make_loft([section(z, top, bot, hw, n, grow) for z, top, bot, hw in stations(p)])


def lerp_station(p: dict, z: float) -> tuple[float, float, float]:
    """(centre y, half height, half width) in mm of the hull's section at `z` mm, linear between the loft's sections."""
    st = stations(p)
    for a, b in zip(st, st[1:]):
        if a[0] <= z <= b[0]:
            t = (z - a[0]) / (b[0] - a[0])
            top, bot, hw = (a[i] + t * (b[i] - a[i]) for i in (1, 2, 3))
            return (top + bot) / 2, (top - bot) / 2, hw
    raise ValueError(f"z {z:.0f} mm is off the hull")


def skin_point(p: dict, z: float, t_deg: float) -> tuple[tuple[float, float, float], tuple[float, float, float]]:
    """A point (mm) on the superellipse section at `z`, at section parameter `t_deg`, and its outward normal in that plane."""
    n = float(p["envelope"]["section_exponent"])
    cy, ry, rx = lerp_station(p, z)
    c, s = math.cos(math.radians(t_deg)), math.sin(math.radians(t_deg))
    ex, ey = abs(c) ** (2 / n), abs(s) ** (2 / n)
    x, y = rx * math.copysign(ex, c), cy + ry * math.copysign(ey, s)
    nx = math.copysign(abs(x / rx) ** (n - 1), x) / rx
    ny = math.copysign(abs((y - cy) / ry) ** (n - 1), y - cy) / ry
    m = math.hypot(nx, ny)
    return (x, y, z), (nx / m, ny / m, 0.0)


def param_at(p: dict, z: float, y: float, side: float) -> float:
    """Section parameter (deg) of the skin point at height `y` on the `side` (+1 starboard, -1 port) of the section at `z`."""
    n = float(p["envelope"]["section_exponent"])
    cy, ry, _ = lerp_station(p, z)
    s = math.copysign(min(1.0, abs((y - cy) / ry)) ** (n / 2), y - cy)
    t = math.degrees(math.asin(s))
    return t if side > 0 else 180.0 - t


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
                        "cutter": cyl(1000 * d["diameter_m"] + SEAT_MARGIN, DOME_OUT)}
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


WELL_PROUD = 2.0                             # a well's cutter starts this far above the skin, so no face of it is coplanar with the skin
WELL_REACH = 250.0                           # a well's cutter reaches this far each side of its skin point (the shell trims it)


def seam_cutters(p: dict) -> dict[str, bd.Shape]:
    """Each named seam's cutter (a thin slab or ring, mm); meeting the skin shell turns it into a groove."""
    pl, w = p["plates"], 1000.0 * float(p["plates"]["groove_width_m"])
    box = lambda dx, dy, dz: bd.Box(dx, dy, dz, align=(bd.Align.MIN, bd.Align.CENTER, bd.Align.CENTER))   # long along +X from the origin
    out: dict[str, bd.Shape] = {}
    z0, y0, tilt = (float(v) for v in pl["seam_dome_collar"])
    slab = bd.Box(8000, 8000, w, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.CENTER))
    out["dome_collar"] = at(slab, 0, 1000 * y0, 1000 * z0, rx=-tilt)       # tilted about X through (y0, z0)
    for name, key in (("roof_edge", "seam_roof_edge"), ("belly_line", "seam_belly_line")):
        ang, a, b = (float(v) for v in pl[key])
        for side, sgn in (("starboard", 1.0), ("port", -1.0)):
            arm = at(box(5000, w, 1000 * (b - a)), 0, 0, 1000 * (a + b) / 2)
            arm = arm.moved(bd.Location((0, 0, 0), (0, 0, ang if sgn > 0 else 180.0 - ang)))
            out[f"{name}_{side}"] = at(arm, 0, 200.0, 0)                  # about the section's mid height
    a, b = (float(v) for v in pl["seam_centreline"])
    out["centreline"] = at(bd.Box(w, 3000, 1000 * (b - a), align=(bd.Align.CENTER, bd.Align.MIN, bd.Align.CENTER)), 0, 800.0, 1000 * (a + b) / 2)
    z, y, r = (float(v) for v in pl["seam_side_bay"])
    for side, sgn in (("starboard", 1.0), ("port", -1.0)):
        ring = bd.Cylinder(1000 * r + w / 2, 2000, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)) \
            - bd.Cylinder(1000 * r - w / 2, 2000, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN))
        out[f"side_bay_{side}"] = frame_solid(ring, (sgn * 700.0, 1000 * y, 1000 * z), (sgn, 0, 0))
    # An exactly upright slab at this station makes the boolean return nothing (an OpenCascade degeneracy against the loft); a tenth of a degree (4 mm over the section) avoids it.
    out["tail_break"] = at(bd.Box(8000, 8000, w, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.CENTER)), 0, 0, 1000 * float(pl["seam_tail_break"][0]), rx=0.1)
    return out


def well_points(p: dict) -> dict[str, list[tuple[tuple[float, float, float], tuple[float, float, float]]]]:
    """Each well run's (skin point, outward normal) list in mm, in fixed counts: `well_count` pockets `well_pitch_m` apart."""
    pl = p["plates"]
    cnt, pitch, off = int(pl["well_count"]), 1000.0 * float(pl["well_pitch_m"]), 1000.0 * float(pl["well_offset_m"])
    runs: dict[str, list] = {}
    zt = 1000.0 * float(pl["seam_tail_break"][0]) + off
    _, ry, rx = lerp_station(p, zt)
    for name, centre in (("tail_break_roof", 90.0), ("tail_break_belly", 270.0)):
        step = math.degrees(pitch / rx)                                   # about the section's half width: the pitch along the arc
        runs[name] = [skin_point(p, zt, centre + (k - (cnt - 1) / 2) * step) for k in range(cnt)]
    z0, y0, tilt = (float(v) for v in pl["seam_dome_collar"])
    for side, sgn in (("starboard", 1.0), ("port", -1.0)):
        pts = []
        for k in range(cnt):
            y = -400.0 - k * pitch * 0.95                                  # down the cheek toward the chin, spaced along the seam
            z = 1000 * z0 + (y - 1000 * y0) * math.tan(math.radians(tilt)) + off      # aft of the seam, on its plane
            pts.append(skin_point(p, z, param_at(p, z, y, sgn)))
        runs[f"dome_collar_{side}"] = pts
    bz, by, br = (1000.0 * float(v) for v in pl["seam_side_bay"])
    for side, sgn in (("starboard", 1.0), ("port", -1.0)):
        pts = []
        for k in range(cnt):
            a = math.radians((k - (cnt - 1) / 2) * math.degrees(pitch / (br + off)))
            z, y = bz + (br + off) * math.cos(a), by + (br + off) * math.sin(a)
            pts.append(skin_point(p, z, param_at(p, z, y, sgn)))
        runs[f"side_bay_{side}"] = pts
    return runs


def well_cutters(p: dict, runs: dict) -> bd.Shape:
    """All wells as one cutter: round cylinders along the skin normals, met with the skin shell `well_depth_m` deep."""
    pl = p["plates"]
    d, depth = 1000.0 * float(pl["well_diameter_m"]), 1000.0 * float(pl["well_depth_m"])
    cyls = []
    for pts in runs.values():
        for (x, y, z), nrm in pts:
            c = bd.Cylinder(d / 2, 2 * WELL_REACH, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.CENTER))
            cyls.append(frame_solid(c, (x, y, z), nrm))
    shell = hull(p, WELL_PROUD) - hull(p, -depth)
    return bd.Compound(cyls) & shell


def parts(p: dict) -> tuple[bd.Shape, bd.Shape, bd.Shape, dict, dict]:
    """(hull body with seats, seams and wells cut, bands, belly hatch seam ring, seats, plate layout for the checks)."""
    body = hull(p)
    ss = seats(p)
    for k, s in ss.items():
        cutter = frame_solid(s["cutter"], s["pos"], s["axis"])
        s["removed_mm3"] = (hull(p) & cutter).volume        # what the pocket takes from the hull (a volume difference of the whole body is too noisy)
        body = body - cutter
    # Seams: each named cutter met with the skin shell (the hull to the groove's depth); wells: round pockets in the same shell.
    shell = hull(p) - hull(p, -1000.0 * float(p["plates"]["groove_depth_m"]))
    grooves = {k: shell & c for k, c in seam_cutters(p).items()}
    runs = well_points(p)
    wells = well_cutters(p, runs)
    for g in grooves.values():              # one at a time: a compound of crossing grooves is far slower
        body = body - g
    for w in wells.solids():
        body = body - w
    layout = {"grooves": grooves, "runs": runs, "wells": wells}
    # Bands: a thin skin, the grown hull cut to the band's z range, less the hull itself.
    grown = hull(p, BAND_T)
    bands = None
    for z0, z1 in p["plates"]["band_z"]:
        # Tilted a tenth of a degree, as the tail break's slab: an exactly upright slab aft of the belly returns nothing against the loft.
        slab = at(bd.Box(6000, 6000, 1000 * (z1 - z0), align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)), 0, 0, 1000 * z0, rx=0.1)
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
    return body, bands, seam, ss, layout


def checks(p: dict, body: bd.Shape, bands: bd.Shape, seam: bd.Shape, ss: dict, layout: dict) -> None:
    env = p["envelope"]
    lo, hi = bbox_mm(body)
    length, width, height = hi[2] - lo[2], hi[0] - lo[0], hi[1] - lo[1]
    # The shell alone, seats cut: the dome and the stern duct stand proud of it and make up the 8 m (#2260; the exterior checks the whole).
    expect(6800 <= length <= 8500, f"length {length:.0f} mm; the shell with its seats cut is 6.8 to 8.5 m")
    expect(3300 <= width <= 3700, f"width {width:.0f} mm; the program allows 3.3 to 3.7 m (#2260)")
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
    plate_checks(p, ss, bands, layout)


def plate_checks(p: dict, ss: dict, bands: bd.Shape, layout: dict) -> None:
    pl = p["plates"]
    hl, hh = bbox_mm(hull(p, 1.0))
    expect(1000 * float(pl["groove_width_m"]) >= 15.0, "groove width at least 15 mm")
    expect(1000 * float(pl["well_diameter_m"]) >= 40.0, "well diameter at least 40 mm")
    expect(0 < 1000 * float(pl["well_depth_m"]) < 1000 * float(pl["groove_depth_m"]) * 2, "wells are recessed, and shallow")
    for name, g in layout["grooves"].items():
        gl, gh = bbox_mm(g)
        expect(g.volume > 2e3, f"seam {name} lies on the skin (it cuts {g.volume:.0f} mm3, nothing)")
        expect(all(gl[i] >= hl[i] and gh[i] <= hh[i] for i in range(3)), f"seam {name} floats off the hull")
    runs = layout["runs"]
    total = sum(len(v) for v in runs.values())
    expect(total <= 150, f"{total} wells; the arc allows at most 150")
    wells = layout["wells"]
    expect(len(wells.solids()) == total, f"{len(wells.solids())} well pockets were cut, not the {total} placed (one is off the skin or two overlap)")
    # Each pocket is the well's cylinder met with the skin shell from WELL_PROUD above the skin to the well depth below it, so
    # none reaches below the depth; its volume must be a full round recess (none is off the skin or half-missing).
    depth, dia = 1000.0 * float(pl["well_depth_m"]), 1000.0 * float(pl["well_diameter_m"])
    one = math.pi * (dia / 2) ** 2 * (depth + WELL_PROUD)
    for w in wells.solids():
        expect(0.9 * one <= w.volume <= 1.3 * one, f"a well pocket is {w.volume:.0f} mm3, not a round recess of {one:.0f}")
    seats = bd.Compound([frame_solid(s["cutter"], s["pos"], s["axis"]) for s in ss.values()])
    expect((wells & seats).volume < 1.0, "a fastener well sits in a seat")
    for lo, hi in pl["band_z"]:
        for name, pts in runs.items():
            for (x, y, z), _ in pts:
                expect(not (1000 * lo - 60 <= z <= 1000 * hi + 60), f"a well of run {name} is within 60 mm of an orange band")
    hatch = mm(p["hatches"]["belly_hatch"])
    r = 1000 * p["hatches"]["diameter_m"] / 2 + SEAM_W
    for name, pts in runs.items():
        for (x, y, z), _ in pts:
            expect(math.hypot(x - hatch[0], z - hatch[2]) > r + 40 or y > -1500, f"a well of run {name} sits on the belly hatch")


def cameras() -> list[dict]:
    return [
        {"name": "three_quarter_front_right", "pos": [11.0, 4.0, -13.0], "look_at": [0.0, 0.2, 0.0], "fov": 40.0, "light": "sea", "reach": 40.0},
        {"name": "side", "pos": [18.0, 0.0, 0.0], "look_at": [0.0, 0.0, 0.0], "ortho": 10.0, "light": "sea", "reach": 40.0},
        {"name": "from_below", "pos": [7.0, -11.0, -9.0], "look_at": [0.0, -0.5, 0.0], "fov": 40.0, "light": "sea", "reach": 40.0},
    ]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    p = load()
    body, bands, seam, ss, layout = parts(p)
    checks(p, body, bands, seam, ss, layout)
    solids = [Solid(body, "hull_metal", shading="smooth", crease_deg=50.0),
              Solid(bands, "control_interface"),
              Solid(seam, "trim_black")]
    # 0.6 rad, not 0.8: at 0.8 the mesher leaves one grooved face of the reshaped hull (#2260) without triangles.
    rep = export_solids_glb(solids, d / f"{SLUG}.glb", "ScoutHullShell", smooth_tol_mm=1.0, smooth_ang=0.6)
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
        "kind": "element", "summary": "The scout's outer hull: lofted body divided by seam grooves with short runs of fastener wells, orange bands, belly hatch seam, seats for the dome, roof insert, module plate, pods and stern duct.",
        "tags": ["vehicle", "scout", "hull", "exterior"], "scene": res(d / f"{SLUG}.tscn"),
        "mount": "placed once at the envelope centre of the scout frame (origin at the envelope centre, bow -Z, +X starboard, Y up); components mount to its seats",
        "program": "assets/models/vehicles/scout/program.yaml",
        "bbox_m": rep["bbox_m"], "triangles": rep["triangles"],
        "seats": {k: {"position_m": [round(c / 1000.0, 4) for c in s["pos"]], "axis": [float(a) for a in s["axis"]]} for k, s in ss.items()},
        "belly_hatch": {"position_m": [round(c / 1000.0, 4) for c in mm(p["hatches"]["belly_hatch"])], "axis": [0.0, -1.0, 0.0],
                        "diameter_m": p["hatches"]["diameter_m"], "note": "flush; #2004 is not built, so only its seam ring"},
        "seams": sorted(layout["grooves"]), "wells": {"well_count": sum(len(v) for v in layout["runs"].values()), "runs": sorted(layout["runs"])},
        "frame": "the program's: bow -Z, +X starboard, Y up, origin at the envelope centre"})
    return {"slug": SLUG, "triangles": rep["triangles"]}
