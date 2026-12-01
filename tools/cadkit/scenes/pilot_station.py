"""pilot_station: the pilot's station in the glass dome: the seat and one knee-height instrument strip (shell arc, #481).

Brief: assets/models/stations/pilot_station/brief.yaml (concept #446, structure from `pilot_strip_primary.png`).
Frame: floor at Y=0, the seat's origin at X=0, Z=0 on the centreline, the pilot facing -Z toward the dome.

The strip is a fascia built of flat facets, one per instrument group, so every instrument lies flat on its facet. It runs
in two wings that follow the dome glass (read from the hull's `layout.json`, placed by the pilot's program position),
standing off it, with an orange end cap either side of a clear gap at the apex. Each wing's section is a raked back
(matching the glass above knee height), a short ledge, and a fascia tilted up toward the eye. Instruments are not
here: this scene leaves a marked anchor for each (the next arc fills them), and a bore in the fascia where the navball's
rear half sinks. Everything the strip is checked against (the glass, the rim ring, the seat's armrests, joysticks and
pedals, the gap, the knee, the sight line) is measured on the solids below.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit import library, mount
from cadkit.solids import Solid, at, expect, export_solids_glb, prism
from cadkit.library import entry, note, out_dir, res, scene_module, scene_path, write_entry
from cadkit.tscn import NodePath, Scene, SName, Xform

SLUG, GROUP = "pilot_station", "stations"
USES: list[str] = ["pilot_seat", "operator_seat", "joystick", "multidisplay", "navball", "depth_finder", "gauge", "digital_gauge",
                   "digital_gauge",                   "lit_toggle", "indicator_lamp"]
TRIANGLE_BUDGET = 15000     # approved on #482 (the station comes to about 14,300): recorded in the entry

# --- where the station sits in the hull (the program's pilot position and the cockpit floor), mm
HULL_Z0 = -3900.0          # program.yaml `pilot` z: the seat's origin
REACH_MM = 750.0           # brief reach_m 0.75, measured from the seated hand (resting on the joystick) to the toggles
HULL_Y0 = -1150.0          # layout.json cockpit floor y
LAYOUT = library.REPO / "assets/models/vehicles/sub_interior/layout.json"
RIM_HALF_MM = 60.0         # build_sub_hull.py RIM_HALF
RIM_INSET_MM = 80.0        # the ring stands this far in from the wall
EYE_MM = np.array([0.0, 1150.0, 0.0])    # seated eye (brief: seated_eye_height_m 1.15), 100 mm above the sphere's centre

# --- the strip's section, in (d, y): d toward the pilot from the back's foot, y up, mm
BOT, TOP = 440.0, 780.0    # foot and top of the back; the strip's top edge is TOP
RAKE = 105.0               # the back leans away from the pilot by this much over its height, as the glass does
LEDGE = 90.0               # the flat top, before the fascia starts
FASCIA_DEG = 40.0          # the fascia's normal is this far above horizontal (toward the eye)
FASCIA_L = 330.0           # fascia length, top to bottom
LIP = 60.0                 # depth of the front's edge face under the fascia
STANDOFF = 85.0            # the foot of the back stands this far off the glass
GAP = 400.0                # the clear gap at the apex, X (#686: the true hemisphere sets how near the wings can start)
FORWARD_DEG = 70.0         # centre-based: depth finder, hologram, navball and multidisplay centres lie within this of the seated eye's forward axis (#686: 35 then 60 were out of reach on a 2.2 m hemisphere)
FORWARD_NAMES = ("DepthFinder", "HologramAnchor", "Navball", "Multidisplay")
CAP_T, CAP_PROUD = 36.0, 10.0    # the orange end cap's thickness along the wing, and how far it stands proud
MARGIN = 10.0              # space between an instrument and its facet's edge, each side

# --- the hologram (#1943): a flat disc in the apex gap, lying parallel to the deck at the emitters' lens height. Two small
# emitters stand on the wings' inner top corners; no pad. The disc's diameter is DISC_FRACTION of the gap between the wings.
HOLO_H = 60.0               # the model's relief above the disc plane
DISC_FRACTION = 0.75
GLASS_MARGIN = 60.0         # the disc's far edge ends this far short of the dome glass
EMIT_R, EMIT_H = 24.0, 26.0 # emitter: radius to the corners, height above the wing's top
EMIT_SIDES = 8
EMIT_INSET = 30.0           # the emitter's centre stands this far along the wing from the cap's inner end
EMIT_NAMES = {"left": "EmitterLeft", "right": "EmitterRight"}

# --- instruments (sizes come from the catalogue entries; settings are those the next arc will set)
SPEED_R, NOISE_R = 0.055, 0.055    # gauge radii, m (were 0.10 and 0.11: #605 stacks the two on one facet)
LAMP_PITCH = 56.0
LAMP_PLATE_T = 8.0
BORE_D, BORE_SIDES = 60.0, 24
PLATE_W, PLATE_H, PLATE_T = 44.0, 12.0, 2.5       # engraved label plate
# where each instrument sits up its facet (mm from the fascia's middle; the fascia is 330 long): #605 stacks them
GAUGE_UP = (98.0, -60.0)           # speed over noise (each about 147 mm tall)
PLATE_DROP_LAMP = 25.0 + 12.0       # below the lamps' 50 mm dark plate: a label plate under each lamp
LAMP_LEDGE_D = -RAKE + LEDGE / 2    # the lamps sit along the middle of the top ledge (d from the back's foot)
LAMP_UP = 8.0                       # shifts the lamp, its dark plate and its label plate to centre on the 90 mm ledge


# --- what each instrument is set to (tier-1 instance settings), and the lamp drivers (readout, threshold, threshold_of, above)
SETTINGS: dict[str, dict] = {}     # the speed gauge's are on its Screen: _digital_screen
TOGGLE_LABELS = {"ExternalLightSwitch": "external light", "ExternalColourSwitch": "external light colour",
                 "CabinLightSwitch": "cabin light", "CabinColourSwitch": "cabin light colour"}
LAMP_DRIVERS = {"BilgeLamp": ("bilge_water_t", 0.25, "bilge_limit", True),     # a quarter of max_surfaceable_bilge_t()
                "Co2Lamp": ("", 0.0, "", True),                                  # no CO2 simulation yet: never lit
                "LowO2Lamp": ("", 0.0, "", False)}                               # no O2 simulation yet: never lit


# the speed gauge is a digital_gauge in version 3 (#1335): inner band the hand (speed, scale +/- top_speed), outer band the radial
# line (throttle, engine_output, -1..+1, full sweep, zero at the top). Same sweep for both (centre 0 = zero at the top).
DIGITAL_ANCHORS = ("SpeedGauge",)
DIGITAL_TEXT = {"title": "SPEED m/s", "label": "SPEED", "label2": "THROTTLE"}
SPEED_SWEEP_DEG = 240.0
SAMPLES = {"speed": 0.0, "top_speed": 3.0, "engine_output": 0.0}
SAMPLE_GROUP = "sub_readouts"


def _digital_extent(radius_m: float) -> tuple[float, float, float]:
    """A digital_gauge's half-width, top and bottom extents (mm): its bezel is round, so the same each way."""
    r = radius_m * 1000.0 * entry("digital_gauge")["extent_radii"]["bezel"]
    return r, r, r


def _gauge_extent(radius_m: float) -> tuple[float, float, float]:
    """A round dial's half-width, top and bottom extents (mm) from the gauge entry."""
    e = entry("gauge")["extent_radii"]
    r = radius_m * 1000.0
    return e["bezel"] * r, e["bezel"] * r, e["plate_bottom"] * r


def _facets() -> dict[str, list[tuple[str, float, str]]]:
    """Per wing: facets from the gap outward: (name, length mm, what it carries). The two wings have equal length (#686):
    the shorter one's last facet is padded."""
    md = entry("multidisplay")["footprint_mm"][0]
    nb = entry("navball")["footprint_mm"][0]
    df = entry("depth_finder")["footprint_mm"][0]
    m2 = 2 * MARGIN
    g = max(2 * _gauge_extent(SPEED_R)[0], 2 * _gauge_extent(NOISE_R)[0]) + m2
    left = [("DepthFinder", df + m2, "depth finder"),
            ("Gauges", g, "speed and throttle gauge over the noise repeater")]
    right = [("Navball", nb + m2, "navball"),
             ("Multidisplay", md + m2, "multidisplay; the three warning lamps along its top ledge")]
    ll, rl = sum(f[1] for f in left), sum(f[1] for f in right)
    if ll < rl:
        left[-1] = (left[-1][0], left[-1][1] + rl - ll, left[-1][2])
    else:
        right[-1] = (right[-1][0], right[-1][1] + ll - rl, right[-1][2])
    return {"left": left, "right": right}


# ---------------------------------------------------------------------------------------------------------------- hull
_HULL: dict = {}


def _dome() -> tuple[np.ndarray, float, float]:
    """The bubble from layout.json's `dome` block, in the station's frame (mm): its centre, its radius and the ring's z.
    The glass is the true sphere on the bow side of the ring plane (z <= ring z); the strip stands inside it."""
    if not _HULL:
        d = json.loads(LAYOUT.read_text())["dome"]
        c = np.array([d["centre"][0] * 1000.0, d["centre"][1] * 1000.0 - HULL_Y0, d["centre"][2] * 1000.0 - HULL_Z0])
        _HULL.update(centre=c, radius=d["radius_m"] * 1000.0, rim=d["ring_z"] * 1000.0 - HULL_Z0)
    return _HULL["centre"], _HULL["radius"], _HULL["rim"]


def halfwidth(z: float, y: float) -> float:
    """How far the glass is from the centreline (X>0 side) at height y and station z, mm (-1e9 where there is none)."""
    c, r, _ = _dome()
    h2 = r * r - (y - c[1]) ** 2 - (z - c[2]) ** 2
    return math.sqrt(h2) if h2 > 0 else -1e9


def inside_dome(x: float, y: float, z: float) -> bool:
    c, r, rim = _dome()
    return z <= rim and float(np.linalg.norm(np.array([x, y, z]) - c)) < r


def glass_distance(pts: np.ndarray) -> np.ndarray:
    """Distance (mm) from each point inside the bubble to the glass, which is the nearest point of the sphere."""
    c, r, _ = _dome()
    return r - np.linalg.norm(pts - c, axis=1)


# ---------------------------------------------------------------------------------------------------------------- strip
def profile() -> list[tuple[float, float]]:
    s, c = math.sin(math.radians(FASCIA_DEG)), math.cos(math.radians(FASCIA_DEG))
    p2 = (-RAKE + LEDGE, TOP)
    p3 = (p2[0] + FASCIA_L * s, p2[1] - FASCIA_L * c)
    return [(0.0, BOT), (-RAKE, TOP), p2, p3, (p3[0], p3[1] - LIP)]


def fascia_dir() -> tuple[float, float]:
    """Unit vector in (d, y) up the fascia, and its normal (toward the pilot, up) is (cos, sin of FASCIA_DEG)."""
    return -math.sin(math.radians(FASCIA_DEG)), math.cos(math.radians(FASCIA_DEG))


def enlarge(prof: list[tuple[float, float]], by: float, keep: tuple[int, ...] = (0, 1)) -> list[tuple[float, float]]:
    """The profile pushed outward by `by`, except the vertices in `keep` (the back stays where it is)."""
    pts = np.array(prof)
    area = sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1] for i in range(len(pts)))
    sign = 1.0 if area < 0 else -1.0       # outward normal of edge e is sign * (ey, -ex) for a clockwise polygon
    out = []
    for i, p in enumerate(pts):
        if i in keep:
            out.append(tuple(p))
            continue
        e0, e1 = p - pts[i - 1], pts[(i + 1) % len(pts)] - p
        n0 = sign * np.array([e0[1], -e0[0]]) / np.linalg.norm(e0)
        n1 = sign * np.array([e1[1], -e1[0]]) / np.linalg.norm(e1)
        m = (n0 + n1) / (1.0 + float(n0 @ n1))
        out.append(tuple(p + by * m))
    return out


def contour(sx: float, z: float) -> tuple[float, float]:
    """The foot of the back at station z: the glass at the foot's height, less the standoff (X sign `sx`)."""
    return sx * (halfwidth(z, BOT) - STANDOFF), z


def walk(sx: float, z0: float, lengths: list[float]) -> list[tuple[float, float]]:
    """Joints (x, z) of a wing, each chord the next length, along the glass contour, from z0 aft."""
    pts = [contour(sx, z0)]
    z = z0
    for length in lengths:
        while True:
            z += 1.0
            q = contour(sx, z)
            if math.dist(q, pts[-1]) >= length:
                pts.append(q)
                break
    return pts


def chord_normals(joints: list[tuple[float, float]]) -> list[np.ndarray]:
    """Per chord, the horizontal unit normal toward the pilot, (x, z)."""
    out = []
    for a, b in zip(joints, joints[1:]):
        t = np.array([b[0] - a[0], b[1] - a[1]])
        t /= np.linalg.norm(t)
        n = np.array([-t[1], t[0]])
        mid = np.array([(a[0] + b[0]) / 2, (a[1] + b[1]) / 2])
        out.append(n if float(n @ (np.array([0.0, 0.0]) - mid)) > 0 else -n)
    return out


def miters(norms: list[np.ndarray]) -> list[np.ndarray]:
    """Per joint, the vector that moves a point d toward the pilot by d along every adjoining chord's normal."""
    m = [norms[0]]
    for a, b in zip(norms, norms[1:]):
        m.append((a + b) / (1.0 + float(a @ b)))
    m.append(norms[-1])
    return m


def section(joint: tuple[float, float], miter: np.ndarray, prof: list[tuple[float, float]]) -> list[tuple[float, float, float]]:
    return [(joint[0] + d * miter[0], y, joint[1] + d * miter[1]) for d, y in prof]


def poly_solid(secs: list[list[tuple[float, float, float]]]) -> bd.Solid:
    """A closed solid through planar sections: side quads between consecutive sections, an end face each."""
    def make(ss):
        faces = []
        for a, b in zip(ss, ss[1:]):
            for k in range(len(a)):
                k2 = (k + 1) % len(a)
                faces.append(bd.Face(bd.Wire.make_polygon([a[k], a[k2], b[k2], b[k]], close=True)))
        for s in (ss[0], ss[-1]):
            faces.append(bd.Face(bd.Wire.make_polygon(list(s), close=True)))
        return bd.Solid(bd.Shell(faces))
    sol = make(secs)
    if sol.volume < 0:
        sol = make(secs[::-1])
    return sol


class Wing:
    """One wing: its joints, miters and facets."""

    def __init__(self, side: str, z0: float) -> None:
        self.side, self.sx = side, (-1.0 if side == "left" else 1.0)
        self.names = ["Cap"] + [n for n, _, _ in _facets()[side]]
        self.carries = ["orange end cap"] + [c for _, _, c in _facets()[side]]
        self.lengths = [CAP_T] + [ln for _, ln, _ in _facets()[side]]
        self.joints = walk(self.sx, z0, self.lengths)
        self.normals = chord_normals(self.joints)
        self.miters = miters(self.normals)
        self.prof = profile()

    def sections(self, i: int, prof=None) -> list[list[tuple[float, float, float]]]:
        p = prof or self.prof
        return [section(self.joints[j], self.miters[j], p) for j in (i, i + 1)]

    def facet_solid(self, i: int) -> bd.Solid:
        return poly_solid(self.sections(i))

    def cap_solid(self) -> bd.Solid:
        return poly_solid(self.sections(0, enlarge(self.prof, CAP_PROUD)))

    def frame(self, i: int, along: float = 0.0, up: float = 0.0, out: float = 0.0) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
        """Mount frame on chord i's fascia: (x, y, z, origin) mm. The origin is the fascia's middle, moved `along` the
        chord toward the pilot's right, `up` the slope and `out` along the normal. Z is out of the face."""
        a, b = np.array(self.joints[i]), np.array(self.joints[i + 1])
        t = (b - a) / np.linalg.norm(b - a)
        n = self.normals[i]
        if t[0] < 0:
            t = -t                                     # +X of an instrument points to the pilot's right
        ud, uy = fascia_dir()
        y_axis = np.array([ud * n[0], uy, ud * n[1]])
        x_axis = np.array([t[0], 0.0, t[1]])
        z_axis = np.cross(x_axis, y_axis)
        p2, p3 = self.prof[2], self.prof[3]
        mid_d, mid_y = (p2[0] + p3[0]) / 2, (p2[1] + p3[1]) / 2
        c = (a + b) / 2 + mid_d * n
        origin = np.array([c[0], mid_y, c[1]]) + along * x_axis + up * y_axis + out * z_axis
        return x_axis, y_axis, z_axis, origin


    def ledge_frame(self, i: int, along: float = 0.0, up: float = 0.0, out: float = 0.0) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
        """Mount frame on chord i's flat top ledge: Z up, +Y away from the pilot (along the ledge), +X toward the pilot's
        right. The origin is the ledge's middle, moved `along` the chord, `up` away from the pilot and `out` upward."""
        a, b = np.array(self.joints[i]), np.array(self.joints[i + 1])
        t = (b - a) / np.linalg.norm(b - a)
        if t[0] < 0:
            t = -t
        n = self.normals[i]
        x_axis = np.array([t[0], 0.0, t[1]])
        y_axis = np.array([-n[0], 0.0, -n[1]])
        z_axis = np.cross(x_axis, y_axis)
        c = (a + b) / 2 + LAMP_LEDGE_D * n
        origin = np.array([c[0], TOP, c[1]]) + along * x_axis + up * y_axis + out * z_axis
        return x_axis, y_axis, z_axis, origin


def _fits_dome(w: Wing) -> bool:
    """The cap and first two facets are inside the dome and 40 mm clear of the glass."""
    for i in range(3):
        p = chord_points(w, i)
        if not all(inside_dome(q[0], q[1], q[2]) for q in p):
            return False
        if glass_distance(p).min() < 40.0:
            return False
    return True


def make_wings() -> dict[str, Wing]:
    """Each wing starts as near the glass's bow as the gap allows: the nearest start whose cap and first facet clear it."""
    wings = {}
    for side in ("left", "right"):
        for z0 in np.arange(-1200.0, -300.0, 5.0):
            w = Wing(side, float(z0))
            low = min(abs(p[0]) for i in (0, 1) for s in w.sections(i, enlarge(w.prof, CAP_PROUD)) for p in s)
            if low >= GAP / 2 + 5.0 and _fits_dome(w):
                wings[side] = w
                break
        else:
            raise ValueError(f"no start for the {side} wing")
    return wings


def real_gap(wings: dict[str, Wing]) -> float:
    """The gap between the wings at the caps' inner ends, mm."""
    return 2.0 * min(abs(q[0]) for w in wings.values() for s_ in w.sections(0, enlarge(w.prof, CAP_PROUD)) for q in s_)


def emitter_frame(w: Wing) -> tuple[np.ndarray, np.ndarray]:
    """An emitter's lens: on the wing's inner top corner, the middle of the ledge at the cap's inner end, standing up.
    (origin mm at the top of the emitter, x axis along the wing toward the pilot's right)"""
    a, b = np.array(w.joints[0]), np.array(w.joints[1])
    t = (b - a) / np.linalg.norm(b - a)         # along the wing, outward
    n = w.normals[0]
    c = a + t * EMIT_INSET + LAMP_LEDGE_D * n
    x = np.array([t[0], 0.0, t[1]])
    if x[0] < 0:
        x = -x
    return np.array([c[0], TOP + EMIT_H, c[1]]), x


def hologram_frame(wings: dict[str, Wing]) -> tuple[np.ndarray, np.ndarray, float]:
    """The hologram's anchor: the centre of the apex gap at the emitters' lens height, Y up. The disc is DISC_FRACTION of the
    gap wide and its far edge ends GLASS_MARGIN short of the glass. (origin mm, x axis, disc radius mm)"""
    r = DISC_FRACTION * real_gap(wings) / 2
    y = TOP + EMIT_H
    c, cr, _ = _dome()
    far_z = float(c[2] - math.sqrt((cr - GLASS_MARGIN) ** 2 - (y - c[1]) ** 2 - c[0] ** 2))      # GLASS_MARGIN off the glass, radially
    return np.array([0.0, y, far_z + r]), np.array([1.0, 0.0, 0.0]), r


# ------------------------------------------------------------------------------------------------------------- anchors
def anchors(wings: dict[str, Wing]) -> dict[str, dict]:
    """Every instrument anchor on the strip: name -> {wing, facet, slug, along, up, out, size mm (w, h), settings}. The
    four light switches are not here: they are the seat's armrest anchors (#686)."""
    lamp = entry("indicator_lamp")
    out: dict[str, dict] = {}

    def add(name, side, facet, slug, w, h, along=0.0, up=0.0, o=0.0, y_range=None, ledge=False, **settings):
        if slug in ("gauge", "digital_gauge"):
            o = mount.stand_off(o)      # the dial's face is drawn on the anchor's Z=0: off the facet by the mount gap
        out[name] = {"wing": side, "facet": facet, "slug": slug, "along": along, "up": up, "out": o, "size": (w, h),
                     "y_range": y_range or (-h / 2, h / 2), "ledge": ledge,
                     "stand_out": entry(slug).get("stand_out_mm") or entry(slug)["depth_mm"]["in_front_of_origin"], "settings": settings}

    add("DepthFinder", "left", 1, "depth_finder", *entry("depth_finder")["footprint_mm"])
    sp, _t, sb = _digital_extent(SPEED_R)
    add("SpeedGauge", "left", 2, "digital_gauge", 2 * sp, _t + sb, up=GAUGE_UP[0], y_range=(-sb, _t), radius=SPEED_R)
    nb, nt, nbot = _gauge_extent(NOISE_R)
    add("NoiseRepeater", "left", 2, "gauge", 2 * nb, nt + nbot, up=GAUGE_UP[1], y_range=(-nbot, nt), radius=NOISE_R)
    add("Navball", "right", 1, "navball", *entry("navball")["footprint_mm"])
    add("Multidisplay", "right", 2, "multidisplay", *entry("multidisplay")["footprint_mm"])
    for k, name in enumerate(("BilgeLamp", "Co2Lamp", "LowO2Lamp")):
        add(name, "right", 2, "indicator_lamp", *lamp["footprint_mm"], along=(k - 1) * LAMP_PITCH, up=LAMP_UP, o=LAMP_PLATE_T,
            y_range=(-PLATE_DROP_LAMP - PLATE_H / 2, 25.0), ledge=True)
    return out


def envelope(wings: dict[str, Wing], a: dict) -> np.ndarray:
    """The eight corners (mm) of an instrument's box: its footprint across the facet and up the slope, from the face to its
    stand-out (the lamps' plate included)."""
    x, y, z, o = anchor_frame(wings, a)
    wd = a["size"][0]
    lo, hi = a["y_range"]
    out = []
    for sx in (-wd / 2, wd / 2):
        for sy in (lo, hi):
            for sz in (-a["out"], a["stand_out"]):
                out.append(o + sx * x + sy * y + sz * z)
    return np.array(out)


def anchor_frame(wings: dict[str, Wing], a: dict) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    w = wings[a["wing"]]
    return (w.ledge_frame if a["ledge"] else w.frame)(a["facet"], a["along"], a["up"], a["out"])


# ---------------------------------------------------------------------------------------------------------------- build
def _loc(origin: np.ndarray, x: np.ndarray, z: np.ndarray) -> bd.Location:
    return bd.Location(bd.Plane(origin=tuple(float(v) for v in origin), x_dir=tuple(float(v) for v in x), z_dir=tuple(float(v) for v in z)))


def solids() -> tuple[list[Solid], dict]:
    wings = make_wings()
    out: list[Solid] = []
    shapes: dict[str, bd.Shape] = {}
    for side, w in wings.items():
        cap = w.cap_solid()
        out.append(Solid(cap, "control_interface"))
        shapes[f"{side}.cap"] = cap
        for i in range(1, len(w.joints) - 1):
            f = w.facet_solid(i)
            if w.names[i] == "Navball":
                x, y, z, o = w.frame(i)
                rb = entry("navball")["panel_cutout"]["diameter_mm"] / 2 / math.cos(math.pi / BORE_SIDES)
                bore = prism(BORE_SIDES, rb, BORE_D + 8.0).moved(_loc(o - z * BORE_D, x, z))
                inner = prism(BORE_SIDES, rb, BORE_D).moved(_loc(o - z * BORE_D, x, z))
                expect((inner - f).volume < 1.0, f"the navball's bore ({BORE_D:.0f} mm deep) stays inside its facet ({(bore - f).volume:.0f} mm3 outside)")
                f = f - bore
                shapes["navball_bore"] = bore
            out.append(Solid(f, "interior_panel"))
            shapes[f"{side}.{w.names[i]}"] = f
    # lamp plate: a dark plate along the right wing's top ledge
    an = anchors(wings)
    bx, by, bz, bo = anchor_frame(wings, an["Co2Lamp"])
    lp = box_plate(2 * LAMP_PITCH + entry("indicator_lamp")["footprint_mm"][0] + 20.0, 50.0, LAMP_PLATE_T).moved(_loc(bo - bz * an["Co2Lamp"]["out"], bx, bz))
    out.append(Solid(lp, "interior_dark"))
    shapes["lamp_plate"] = lp
    # engraved label plates under each lamp: shapes only, no text (art direction)
    for name, a in an.items():
        if a["slug"] != "indicator_lamp":
            continue
        x, y, z, o = anchor_frame(wings, a)
        centre = o - y * PLATE_DROP_LAMP - z * a["out"]
        pl = label_plate()
        out.append(Solid(pl.moved(_loc(centre, x, z)), "interior_dark"))
        shapes[f"plate.{name}"] = pl.moved(_loc(centre, x, z))
    # the hologram's two emitters, on the wings' inner top corners (there is no pad)
    for side, w in wings.items():
        eo, ex = emitter_frame(w)
        em = prism(EMIT_SIDES, EMIT_R, EMIT_H, chamfer_top=4.0).moved(_loc(eo - np.array([0.0, EMIT_H, 0.0]), ex, np.array([0.0, 1.0, 0.0])))
        out.append(Solid(em, "trim_black"))
        shapes[f"{side}.emitter"] = em
    ho, _hx, hr = hologram_frame(wings)
    figures = _check(wings, shapes, ho, hr)
    return out, {"wings": wings, "shapes": shapes, "figures": figures, "holo": ho}


def label_plate() -> bd.Shape:
    """An engraved label plate: a thin dark plate with two grooves cut into it (a long bar and a short one)."""
    pl = box_plate(PLATE_W, PLATE_H, PLATE_T)
    for dx, w in ((-4.0, 22.0), (14.0, 8.0)):
        groove = bd.Box(w, 2.0, 1.2, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)).moved(
            bd.Location((dx, 0.0, PLATE_T - 0.8)))
        pl = pl - groove
    return pl


def box_plate(w: float, h: float, t: float) -> bd.Shape:
    return bd.Box(w, h, t, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN))


def chord_points(w: Wing, i: int) -> np.ndarray:
    """Sample points (mm) on chord i's edges, 25 mm apart."""
    prof = enlarge(w.prof, CAP_PROUD) if i == 0 else w.prof
    a, b = w.sections(i, prof)
    n = max(2, int(math.dist(w.joints[i], w.joints[i + 1]) / 25.0) + 1)
    return np.array([np.array(pa) + t * (np.array(pb) - np.array(pa)) for pa, pb in zip(a, b) for t in np.linspace(0, 1, n)])


def strip_points(wings: dict[str, Wing], holo: np.ndarray, holo_r: float) -> dict[str, np.ndarray]:
    """Sample points (mm) on every part of the strip, by name: its edges at 25 mm, the emitters, and the hologram's envelope."""
    pts: dict[str, np.ndarray] = {}
    for side, w in wings.items():
        for i in range(len(w.joints) - 1):
            pts[f"{side}.{w.names[i]}"] = chord_points(w, i)
    for side, w in wings.items():
        eo, _ = emitter_frame(w)
        e_ring = np.array([(EMIT_R * math.cos(t), 0.0, EMIT_R * math.sin(t)) for t in np.linspace(0, 2 * math.pi, 8, endpoint=False)])
        pts[f"{side}.Emitter"] = np.concatenate([eo + e_ring, eo + e_ring - np.array([0.0, EMIT_H, 0.0])])
    ang = np.linspace(0, 2 * math.pi, 48, endpoint=False)
    ring = np.array([(holo_r * math.cos(t), 0.0, holo_r * math.sin(t)) for t in ang])
    pts["hologram"] = np.concatenate([holo + ring, holo + ring + np.array([0.0, HOLO_H, 0.0])])
    return pts


def _check(wings: dict[str, Wing], shapes: dict[str, bd.Shape], holo: np.ndarray, holo_r: float) -> dict:
    left, right = wings["left"], wings["right"]
    pts = strip_points(wings, holo, holo_r)
    allp = np.concatenate(list(pts.values()))
    strip = {k: v for k, v in shapes.items() if k not in ("navball_bore",)}
    # --- the section and the wings
    expect(abs(left.joints[0][1] - right.joints[0][1]) < 6.0, "the two wings start at the same depth, to the gap")
    # --- the gap: nothing crosses the apex
    for k, p in pts.items():
        side = k.split(".")[0]
        if side == "left":
            expect(p[:, 0].max() <= -GAP / 2 + 0.5, f"nothing of {k} crosses the gap ({p[:, 0].max():.0f} mm, gap edge {-GAP / 2:.0f})")
        elif side == "right":
            expect(p[:, 0].min() >= GAP / 2 - 0.5, f"nothing of {k} crosses the gap ({p[:, 0].min():.0f} mm, gap edge {GAP / 2:.0f})")
    for k, s in strip.items():
        lo, hi = s.bounding_box().min.X, s.bounding_box().max.X
        expect(hi <= -GAP / 2 + 0.5 or lo >= GAP / 2 - 0.5, f"{k}'s solid does not cross the gap ({lo:.0f}..{hi:.0f})")
    expect("hologram_pad" not in shapes and not any("pad" in k for k in shapes), "there is no hologram pad solid")
    gap_w = real_gap(wings)
    expect(abs(2 * holo_r - DISC_FRACTION * gap_w) < 1.0, f"the disc ({2 * holo_r:.0f} mm across) is {DISC_FRACTION} of the gap between the wings ({gap_w:.0f} mm)")
    expect(np.abs(pts["hologram"][:, 0]).max() <= gap_w / 2 - 20.0 and abs(holo[0]) < 0.5,
           f"the disc lies between the wings, centred on the apex ({np.abs(pts['hologram'][:, 0]).max():.0f} mm out, gap edge {gap_w / 2:.0f})")
    # --- the dome: inside the glass, clear of it, short of the rim ring
    near = 1e9
    for k, p in pts.items():
        for q in p:
            expect(inside_dome(q[0], q[1], q[2]), f"{k} is inside the dome at {q.round(0)}")
        d = float(glass_distance(p).min())
        near = min(near, d)
        expect(d >= 25.0, f"{k} stays clear of the glass ({d:.0f} mm)")
    rim_z = _dome()[2]
    rim_near = rim_z - RIM_HALF_MM
    zmax = float(allp[:, 2].max())
    expect(zmax <= rim_near - 100.0, f"the strip ends {rim_near - zmax:.0f} mm short of the rim ring (at {rim_near:.0f} mm), 100 needed")
    # --- knee height and the sight line
    top = max(p[:, 1].max() for k, p in pts.items() if k != "hologram")
    expect(600.0 <= top <= 900.0, f"knee height: the strip's top edge is {top:.0f} mm above the floor (600 to 900)")
    expect(min(p[:, 1].min() for k, p in pts.items() if k != "hologram") >= 300.0, "the strip's underside is clear of the floor and the footrest")
    holo_top = float(holo[1] + HOLO_H)
    # --- the hologram's disc: lies flat at wing-top height, far edge clear of the glass, emitters on the inner corners
    glass_margin = float(glass_distance(pts["hologram"][:48]).min())
    expect(glass_margin >= GLASS_MARGIN - 1.0, f"the disc's far edge is {glass_margin:.0f} mm short of the glass ({GLASS_MARGIN:.0f} needed)")
    expect(abs(glass_margin - GLASS_MARGIN) < 25.0, f"the disc's far edge ends just short of the glass ({glass_margin:.0f} mm, about {GLASS_MARGIN:.0f})")
    expect(abs(holo[1] - (TOP + EMIT_H)) < 0.5, f"the disc is at wing-top height, level with the emitters' lenses ({holo[1]:.0f} mm)")
    for side, w in wings.items():
        eo, _ex = emitter_frame(w)
        expect(abs(eo[1] - holo[1]) < 0.5, f"the {side} emitter's lens is in the disc's plane")
        inner = abs(w.joints[0][0])
        expect(inner <= abs(eo[0]) <= inner + CAP_T + EMIT_R + 30.0, f"the {side} emitter stands on the wing's inner corner ({abs(eo[0]):.0f} mm out, the wing starts at {inner:.0f})")
        expect((eo[0] < 0) == (side == "left"), f"the {side} emitter is on its own wing")
        expect(abs(eo[0]) - EMIT_R >= GAP / 2 and abs(eo[0]) > holo_r, f"the {side} emitter is clear of the gap and of the disc's edge")
        expect(abs(eo[2] - holo[2]) < holo_r + 200.0, f"the {side} emitter faces the disc (z {eo[2]:.0f} against the disc's {holo[2]:.0f})")
    expect(allp[:, 1].max() <= holo_top + 0.01, f"nothing rises above the hologram's top ({allp[:, 1].max():.0f} mm vs {holo_top:.0f} mm)")
    worst = -99.0
    for k, p in pts.items():
        if k == "hologram":
            continue
        d = p - EYE_MM
        elev = np.degrees(np.arctan2(d[:, 1], np.hypot(d[:, 0], d[:, 2])))
        worst = max(worst, float(elev.max()))
    expect(worst <= -8.0, f"the strip is below the seated eye's horizon by {-worst:.0f} degrees at its highest point (8 or more)")
    hd = holo - EYE_MM
    holo_elev = math.degrees(math.atan2(holo_top - EYE_MM[1], math.hypot(hd[0], hd[2]) - holo_r))
    expect(holo_elev < 0, f"the hologram's top is below the eye's horizon ({holo_elev:.0f} degrees)")
    # --- the seat, its armrests, joysticks and pedals
    seat = [s.shape for s in scene_module("operator_seat").solids()] + [s.shape for s in scene_module("pilot_seat").solids()]
    seat_all = bd.Compound(seat)
    for k, s in strip.items():
        d = s.distance_to(seat_all)
        expect(d >= 100.0, f"{k} is clear of the seat, armrests and pedals ({d:.0f} mm, 100 needed)")
    js = entry("joystick")
    arm_x = scene_module("operator_seat").ARM_X
    pm = scene_module("pilot_seat")
    stick_far = js["stand_out_mm"]
    jdist = 1e9
    for sx in (-1, 1):
        pivot = np.array([sx * arm_x, pm.ARM_TOP, pm.JOY_Z])
        d = float(np.min(np.linalg.norm(allp - pivot, axis=1))) - stick_far
        jdist = min(jdist, d)
    expect(jdist >= 100.0, f"the strip is {jdist:.0f} mm clear of the sticks' whole sweep (100 needed)")
    # --- the anchors sit on their facets, and their instruments fit and clear the view
    an = anchors(wings)
    reach = {}
    ud, uy = fascia_dir()
    for name, a in an.items():
        w = wings[a["wing"]]
        x, y, z, o = anchor_frame(wings, a)
        fl = math.dist(w.joints[a["facet"]], w.joints[a["facet"] + 1])
        wd, ht = a["size"]
        expect(abs(a["along"]) + wd / 2 <= fl / 2 - 10.0, f"{name} ({wd:.0f} mm) fits across its facet ({fl:.0f} mm)")
        lo_y, hi_y = a["up"] + a["y_range"][0], a["up"] + a["y_range"][1]
        span = LEDGE if a["ledge"] else FASCIA_L
        expect(max(abs(lo_y), abs(hi_y)) <= span / 2 - 5.0, f"{name} ({lo_y:.0f} to {hi_y:.0f} mm from its {'ledge' if a['ledge'] else 'fascia'}'s middle) fits up it ({span:.0f} mm)")
        expect(float(z @ np.array([0.0, 1.0, 0.0])) > 0.5, f"{name} faces up toward the eye")
        top_y = o[1] + abs(y[1]) * ht / 2 + z[1] * a["stand_out"]
        expect(top_y <= holo_top, f"{name} does not rise above the hologram's top ({top_y:.0f} mm)")
        to_eye = EYE_MM - o
        to_eye /= np.linalg.norm(to_eye)
        need = 0.3 if a["ledge"] else 0.55      # the lamps lie flat on the ledge, seen at a grazing angle
        expect(float(z @ to_eye) >= need, f"{name}'s face is within {math.degrees(math.acos(need)):.0f} degrees of the line to the eye")
        reach[name] = round(float(np.linalg.norm(o - EYE_MM)))
    # --- every instrument's whole envelope (its footprint box out to its stand-out): inside the wing, clear of its
    # neighbours, short of the glass, off the gap and below the eye's horizon
    boxes = {name: envelope(wings, a) for name, a in an.items()}
    for name, c in boxes.items():
        for q in c:
            expect(inside_dome(q[0], q[1], q[2]), f"{name}'s envelope is inside the dome at {q.round(0)}")
        d = float(glass_distance(c).min())
        expect(d >= 20.0, f"{name}'s envelope stays clear of the glass ({d:.0f} mm, 20 needed)")
        side = an[name]["wing"]
        gx = np.abs(c[:, 0]).min()
        expect(gx >= GAP / 2 + 0.5 and (c[:, 0] < 0).all() == (side == "left"),
               f"{name} is on its own wing, clear of the gap ({gx:.0f} mm from the centreline, gap edge {GAP / 2:.0f})")
        dd = c - EYE_MM
        elev = float(np.degrees(np.arctan2(dd[:, 1], np.hypot(dd[:, 0], dd[:, 2]))).max())
        expect(elev <= -5.0, f"{name}'s highest point is {-elev:.0f} degrees below the eye's horizon (5 or more)")
        expect(c[:, 1].max() <= holo_top, f"{name}'s envelope stays below the hologram's top ({c[:, 1].max():.0f} mm)")
    names = list(an)
    for i, n1 in enumerate(names):
        for n2 in names[i + 1:]:
            if an[n1]["wing"] != an[n2]["wing"] or an[n1]["facet"] != an[n2]["facet"] or an[n1]["ledge"] != an[n2]["ledge"]:
                continue
            x1, _, _, o1 = anchor_frame(wings, an[n1])
            x2, _, _, o2 = anchor_frame(wings, an[n2])
            across = abs(float((o2 - o1) @ x1)) - an[n1]["size"][0] / 2 - an[n2]["size"][0] / 2
            a1, a2 = an[n1], an[n2]
            up_gap = max(a1["up"] + a1["y_range"][0] - (a2["up"] + a2["y_range"][1]), a2["up"] + a2["y_range"][0] - (a1["up"] + a1["y_range"][1]))
            gap = max(across, up_gap)      # side by side, or one above the other
            expect(gap >= 8.0, f"{n1} and {n2} are {gap:.0f} mm apart on their facet (8 needed)")
    # the four light switches are the seat's armrest anchors: the seated hand resting on its joystick reaches each (#482, #686)
    pm_ = scene_module("pilot_seat")
    arm_x_ = scene_module("operator_seat").ARM_X
    hands = [np.array([sx * arm_x_, pm_.HAND_UP + pm_.ARM_TOP, pm_.JOY_Z]) for sx in (-1, 1)]
    lt = entry("lit_toggle")
    hand_reach = {}
    for name, sx, idx in pm_.MOUNTS:
        tx, tz = pm_.toggle_xz(sx, idx)
        base = np.array([tx, pm_.ARM_TOP + pm_.MOUNT_GAP, tz])
        tip = base + np.array([0.0, lt["stand_out_mm"], 0.0])         # the bat's reach: the worse of the base and this point
        hand_reach[name] = round(max(min(float(np.linalg.norm(p - h)) for h in hands) for p in (base, tip)))
        expect(hand_reach[name] <= REACH_MM, f"{name} is {hand_reach[name]} mm from the nearer resting hand (reach {REACH_MM:.0f} mm)")
    # --- the wings: equal length, and the order of each from the gap outward
    def wing_len(w: Wing) -> float:
        return sum(math.dist(p, q) for p, q in zip(w.joints, w.joints[1:]))
    expect(abs(wing_len(left) - wing_len(right)) < 1.0, f"the two wings have equal length ({wing_len(left):.0f} and {wing_len(right):.0f} mm)")
    gap_real = real_gap(wings)
    expect(gap_real >= GAP, f"the apex gap is {gap_real:.0f} mm at the caps' inner ends (the brief's {GAP:.0f} mm or more)")
    order = {"left": ["DepthFinder", "SpeedGauge"], "right": ["Navball", "Multidisplay"]}
    for side, names in order.items():
        xs = [abs(anchor_frame(wings, an[n])[3][0]) for n in names]
        expect(xs == sorted(xs), f"the {side} wing's order from the gap outward: {', '.join(names)}")
    lamp_y = [anchor_frame(wings, an[n])[3][1] for n in ("BilgeLamp", "Co2Lamp", "LowO2Lamp")]
    expect(max(lamp_y) - min(lamp_y) < 1.0 and max(lamp_y) + 30.0 <= holo_top and abs(max(lamp_y) - TOP) < 40.0,
           f"the three lamps are in one row on the right wing's top ledge ({lamp_y[0]:.0f} mm up), below the hologram's top ({holo_top:.0f} mm)")
    # --- the forward-view check: these four are read without a head turn, within FORWARD_DEG of the eye's forward axis (-Z)
    fwd = np.array([0.0, 0.0, -1.0])

    def off_axis(p: np.ndarray) -> float:
        v = p - EYE_MM
        return math.degrees(math.acos(float(v @ fwd) / float(np.linalg.norm(v))))
    forward = {}
    for name in FORWARD_NAMES:
        centre = holo if name == "HologramAnchor" else anchor_frame(wings, an[name])[3]
        corners = pts["hologram"] if name == "HologramAnchor" else boxes[name]
        forward[name] = {"centre_deg": round(off_axis(centre), 1), "worst_corner_deg": round(max(off_axis(q) for q in corners), 1)}
        expect(forward[name]["centre_deg"] <= FORWARD_DEG, f"{name}'s centre is {forward[name]['centre_deg']:.1f} degrees off the eye's forward axis ({FORWARD_DEG:.0f} or less)")
    half_angle = max(v["centre_deg"] for v in forward.values())
    # the navball's keep-clear behind its face
    nb = entry("navball")
    expect(BORE_D >= nb["keep_clear_mm"]["behind_face"], f"the bore ({BORE_D:.0f} mm) holds the ball's {nb['keep_clear_mm']['behind_face']:.0f} mm behind the face")
    expect(nb["panel_cutout"]["shape"] == "round", f"the bore is the navball's {nb['panel_cutout']['diameter_mm']:.0f} mm round cutout")
    return {"strip_top_mm": round(top), "hologram_top_mm": round(holo_top), "hologram_disc_radius_mm": round(holo_r), "hologram_glass_margin_mm": round(glass_margin),
            "glass_clearance_mm": round(near),
            "gap_mm": round(gap_real), "forward_view_half_angle_deg": half_angle, "forward_view_deg": forward,
            "wing_length_mm": round(wing_len(left)), "eye_to_anchor_mm": reach, "toggle_hand_reach_mm": hand_reach, "rim_ring_clear_mm": round(rim_near - zmax),
            "stick_clearance_mm": round(jdist)}


def _digital_screen(s: Scene, name: str, a: dict) -> None:
    """The digital speed gauge's Screen: version 3, speed on the hand, throttle on the outer line (a node override)."""
    top = {"script": s.ext("Script", "res://src/interact/digital_gauge_value.gd")}
    v1 = s.sub("Resource", f"{name}_speed", {"script": top["script"], "readout": SName("speed"), "scale_readout": SName("top_speed"),
                                            "sweep_deg": SPEED_SWEEP_DEG, "sweep_center_deg": 0.0})
    v2 = s.sub("Resource", f"{name}_throttle", {"script": top["script"], "readout": SName("engine_output"), "min_value": -1.0,
                                               "max_value": 1.0, "sweep_deg": SPEED_SWEEP_DEG, "sweep_center_deg": 0.0})
    s.node("Screen", parent=f"Anchors/{name}", type_=None,
           props={"version": 3, "value": v1, "value2": v2, **DIGITAL_TEXT})


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sol, info = solids()
    wings, fig, holo = info["wings"], info["figures"], info["holo"]
    rep = export_solids_glb(sol, d / f"{SLUG}_strip.glb", "PilotStrip")
    seat_tris = entry("pilot_seat")["triangles"]
    shell_tris = rep["triangles"] + seat_tris
    an = anchors(wings)
    pm = scene_module("pilot_seat")
    inst = sum(entry(a["slug"])["triangles"] for a in an.values()) + len(pm.MOUNTS) * entry("lit_toggle")["triangles"]
    total = shell_tris + inst
    expect(total <= TRIANGLE_BUDGET, f"the whole station ({total} triangles: shell and seat {shell_tris}, instruments {inst}) is within {TRIANGLE_BUDGET}")
    s = Scene("PilotStation")
    s.node("Seat", instance=scene_path("pilot_seat"))
    s.node("Strip", instance=rep["glb"])
    s.node("Anchors")
    s.node("Drivers")
    for name, a in an.items():
        x, y, z, o = anchor_frame(wings, a)
        props = {"transform": Xform.frame(x, y, z, tuple(o / 1000.0))}
        props.update(SETTINGS.get(name, {}))
        if a["slug"] == "gauge":
            props["radius"] = a["settings"]["radius"]
        elif a["slug"] == "digital_gauge":      # the kit scene scales X and Y of its root by radius / 0.1 and leaves Z
            k = a["settings"]["radius"] / 0.1
            props["transform"] = Xform.frame(x * k, y * k, z, tuple(o / 1000.0))
        inst_path = "res://src/noise/noise_gauge.tscn" if name == "NoiseRepeater" else scene_path(a["slug"])
        s.node(name, parent="Anchors", instance=inst_path, props=props)
        if name in DIGITAL_ANCHORS:
            _digital_screen(s, name, a)
    # the four light switches sit at the seat's armrest anchors (same node names, the seat's frames; the seat is at the origin)
    for name, sx, idx in pm.MOUNTS:
        s.node(name, parent="Anchors", instance=scene_path("lit_toggle"),
               props={"transform": pm.mount_xform(sx, idx), "label": TOGGLE_LABELS[name]})
    for lamp, (readout, threshold, of, above) in LAMP_DRIVERS.items():
        props = {"lamp": NodePath(f"../../Anchors/{lamp}"), "above": above}
        if readout:
            props.update({"readout": SName(readout), "threshold": threshold})
            if of:
                props["threshold_of"] = SName(of)
        s.node(f"{lamp}Driver", parent="Drivers", type_="Node", script="res://src/interact/threshold_lamp.gd", props=props)
    ho, hx, _hr = hologram_frame(wings)
    s.node("HologramAnchor", parent="Anchors",
           props={"transform": Xform.frame(hx, (0, 1, 0), np.cross(hx, (0, 1, 0)), tuple(ho / 1000.0))})
    for side, w in wings.items():
        eo, ex = emitter_frame(w)
        s.node(EMIT_NAMES[side], parent="Anchors",
               props={"transform": Xform.frame(ex, (0, 1, 0), np.cross(ex, (0, 1, 0)), tuple(eo / 1000.0))})
    s.write(d / f"{SLUG}.tscn")
    sx, sy, sz, so = anchor_frame(wings, an["SpeedGauge"])
    _cameras(d, so, sz)
    review = d / "review"
    (review / "samples.json").write_text(json.dumps({"group": SAMPLE_GROUP, "values": SAMPLES}, indent=1) + "\n")
    note(review / "samples.json")
    mounts = [mount.record(f"Anchors/{n}", a["slug"], a["out"], f"{a['wing']} wing facet {a['facet']}")
              for n, a in an.items() if a["slug"] in ("gauge", "digital_gauge")]
    stand = {m["offset_mm"] for m in mounts}
    expect(mounts and min(stand) > mount.COPLANAR_TOL_MM and not mount.problems(SLUG, {"mounts": mounts}, entry),
           f"no gauge face (back, dial face on Z=0, bezel front) within {mount.COPLANAR_TOL_MM} mm of its facet; gap {sorted(stand)} mm")
    write_entry(GROUP, SLUG, {
        "mounts": mounts,
        "kind": "station",
        "summary": "Pilot's station: the pilot seat on the centreline facing -Z, and one knee-height instrument strip low against the "
                   "dome in two equal faceted wings with orange end caps either side of a clear gap (400 mm). Left wing from the "
                   "gap outward: depth finder, then the speed/throttle gauge over the noise repeater; a small hologram emitter stands on "
                   "each wing's inner top corner and the hologram is a disc in the apex gap between them, lying flat; "
                   "right wing: navball, multidisplay, and the BILGE, CO2 and LOW O2 lamps in a row along its top ledge. The four "
                   "light switches are lit_toggles at the seat's armrest anchors. Every instrument is placed: the scenes sit at "
                   "the anchors, the lamps have ThresholdLamp drivers (bilge wired; CO2 and O2 unwired), the speed gauge's scale "
                   "follows the sub's top speed, and each switch and lamp has an engraved label plate.",
        "tags": ["station", "pilot", "strip", "dome", "helm", "seat"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": None,
                      "wire": {"seat": "Seat/SitPoint (PilotSeat binds it; Seat/ThrottleJoystick and Seat/FlightJoystick take a JoystickIndicator)",
                               "anchors": "Anchors/<name> (Node3D; mount frame: +Z out of the fascia, +Y up the slope, +X toward the pilot's right)",
                               "left_wing": "DepthFinder, SpeedGauge and NoiseRepeater (stacked) from the gap outward; EmitterLeft and EmitterRight on the wings' inner top corners; HologramAnchor at the centre of the apex gap at the emitters' height, Y up (the disc lies parallel to the deck)",
                               "right_wing": "Navball, Multidisplay (from the gap outward); BilgeLamp, Co2Lamp, LowO2Lamp in a row on a dark plate "
                                             "along its top ledge (8 mm proud, facing up)",
                               "switches": "ExternalLightSwitch, ExternalColourSwitch, CabinLightSwitch, CabinColourSwitch are lit_toggle "
                                           "instances at the pilot_seat's armrest anchors (same names and frames as Seat/<name>)",
                               "instances": "each Anchors/<name> is the instrument's scene; Drivers/<Lamp>Driver are ThresholdLamps; "
                                            "HeadlightSwitch and CabinSwitch bind the switches by node name"}},
        "footprint_mm": [round(float(2 * max(abs(w.joints[-1][0]) for w in wings.values()))), round(float(-min(w.joints[0][1] for w in wings.values()) + 400))],
        "mount": "floor at Y=0, seat origin on the centreline at X=0, Z=0; the pilot faces -Z; the strip is ahead at -Z",
        "placement": {"hull_z_m": HULL_Z0 / 1000.0, "hull_floor_y_m": HULL_Y0 / 1000.0,
                      "note": "the dome check assumes the seat origin at the program's pilot z (-3.9 m) and the cockpit floor (y -1.15 m)"},
        "seated_eye_height_m": float(EYE_MM[1] / 1000.0),
        "context": ["dome glass and rim ring of assets/models/vehicles/sub_interior (checked against, not built)"],
        "uses": list(USES),
        "triangles": total,
        "triangle_budget": TRIANGLE_BUDGET,
        "triangles_by_part": {"strip": rep["triangles"], "pilot_seat": seat_tris, "instruments": inst},
        "checks": fig,
    })
    return {"slug": SLUG, "triangles": total, "strip": rep["triangles"]}


def _speed_cams(at_mm: np.ndarray, out: np.ndarray) -> list[dict]:
    """Close-ups of the digital speed gauge: idle, half and full throttle (speed following), and full under red light."""
    c = at_mm / 1000.0
    pos = [round(float(v), 3) for v in c + out * 0.45]
    look = [round(float(v), 3) for v in c]
    base = {"pos": pos, "look_at": look, "fov": 35.0}
    return [{"name": "speed_idle", **base, "values": {"speed": 0.0, "engine_output": 0.0}},
            {"name": "speed_half", **base, "values": {"speed": 1.5, "engine_output": 0.5}},
            {"name": "speed_full", **base, "values": {"speed": 3.0, "engine_output": 1.0}},
            {"name": "speed_full_red", **base, "light": "red", "values": {"speed": 3.0, "engine_output": 1.0}}]


def _cameras(d, speed_at: np.ndarray, speed_out: np.ndarray) -> None:
    """Review cameras: the concept viewpoints, the seated eye (white and red light), orthographic profile, front and plan."""
    eye = [round(float(v) / 1000, 3) for v in EYE_MM]
    cams = [
        {"name": "concept_pilot_view", "pos": eye, "look_at": [0.0, 0.62, -1.0], "fov": 100.0},
        {"name": "concept_behind", "pos": [0.0, 1.75, 1.7], "look_at": [0.0, 0.7, -0.6], "fov": 60.0},
        {"name": "operator_eye", "pos": eye, "look_at": [0.0, 0.62, -1.0], "fov": 75.0},
        {"name": "operator_eye_red", "pos": eye, "look_at": [0.0, 0.62, -1.0], "fov": 75.0, "light": "red"},
        *_speed_cams(speed_at, speed_out),
        {"name": "profile_right", "pos": [4.0, 0.7, -0.4], "look_at": [0.0, 0.7, -0.4], "ortho": 2.4},
        {"name": "front", "pos": [0.0, 0.7, 4.0], "look_at": [0.0, 0.7, 0.0], "ortho": 2.4},
        {"name": "plan", "pos": [0.0, 4.0, -0.4], "look_at": [0.0, 0.0, -0.4], "ortho": 3.0, "up": [0, 0, -1]},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
