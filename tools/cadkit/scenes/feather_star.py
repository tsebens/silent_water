"""Feather star (organics): a 25 cm crinoid, ten feathered arms rising from a small cup, curled cirri below.

Concept #1242: assets/models/organics/feather_star/concept/. Rigged (arc #1485): a `root` bone and a 3-bone chain per arm
(`a<k>_0`..`a<k>_2`, base to tip, 31 bones). An arm's spine is skinned along its chain; its pinnules are bound rigidly to the
arm's bone nearest them; the cup and cirri follow `root`. No script or behaviour. Frame (organics,
asset_process.md section 1): Y up, base on Y=0, centred on X/Z, front toward +Z (the star is radially symmetric).

Ten arms at 36 degrees: each a thin spine that leaves the cup nearly flat, flares outward, then bends up and slightly
back in; two rows of flat pinnule blades run along it, one each side, shortest at the ends. The spine is yellow, the
pinnules yellow near the root and tip and black between (the concept's colour blocking). The cup is a lathed bowl open
at the top, five cirri under it curl out and down to hooked tips, banded yellow and black. Every piece is an open shell
of triangles, smooth-shaded; nothing is unioned.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "feather_star", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
SPAN_MM = 250.0                 # tip to tip across the flared arms
ARMS = 10
SEED = 5
YELLOW, BLACK = "organic_ochre", "organic_cavity"       # existing organic roles; no new swatch
CUP_Y = 62.0                    # height of the cup's rim
SPINE_SEGS = 14
PINNULES = 22                   # per side per arm
ARM_BONES = 3                   # bones per arm chain, base first
MAX_BIND_MM = 120.0             # far-binding limit: a pinnule tip is at most about 50 mm from its bone


def unit(v: np.ndarray) -> np.ndarray:
    return v / np.linalg.norm(v)


def oriented(t: tuple, ref: np.ndarray) -> tuple:
    q = np.cross(t[1] - t[0], t[2] - t[0])
    return t if np.dot(q, (t[0] + t[1] + t[2]) / 3.0 - ref) > 0 else (t[0], t[2], t[1])


def arm_curve(length: float, bend: float) -> list[tuple[np.ndarray, np.ndarray]]:
    """Spine points (r, y) and unit tangents in the arm's radial plane. Leaves the cup 20 degrees above flat, turns
    up to near vertical by mid-length, and ends leaning slightly inward."""
    pts = []
    p = np.array([26.0, CUP_Y - 12.0])
    n = 60
    for i in range(n + 1):
        t = i / n
        ang = math.radians(10.0 + 62.0 * min(1.0, t / 0.6) ** 0.8 * bend + 20.0 * max(0.0, t - 0.6) * 2.5)
        d = np.array([math.cos(ang), math.sin(ang)])
        pts.append((p.copy(), d))
        p = p + d * length / n
    return pts


def at(curve, t: float) -> tuple[np.ndarray, np.ndarray]:
    f = t * (len(curve) - 1)
    i = min(int(f), len(curve) - 2)
    u = f - i
    return curve[i][0] * (1 - u) + curve[i + 1][0] * u, unit(curve[i][1] * (1 - u) + curve[i + 1][1] * u)


def frame(az: float, rp: np.ndarray):
    radial = np.array([math.sin(az), 0.0, math.cos(az)])
    side = np.array([math.cos(az), 0.0, -math.sin(az)])
    pos = radial * rp[0] + np.array([0.0, rp[1], 0.0])
    return pos, radial, side


def spine_points(az: float, curve) -> list[np.ndarray]:
    return [frame(az, at(curve, i / SPINE_SEGS)[0])[0] for i in range(SPINE_SEGS + 1)]


def arm(az: float, length: float, bend: float, yellow: list, pin: dict) -> None:
    """Spine triangles go into `yellow`; pinnule triangles into `pin[(bone, colour)]`."""
    curve = arm_curve(length, bend)
    # spine: a 4-sided tube, thicker at the root
    rings = []
    for i in range(SPINE_SEGS + 1):
        t = i / SPINE_SEGS
        rp, d = at(curve, t)
        c, radial, side = frame(az, rp)
        nrm3 = radial * -d[1] + np.array([0.0, d[0], 0.0])           # in-plane normal
        r = 7.5 * (1 - t) + 2.2
        rings.append((c, [c + side * r, c + nrm3 * r * 0.7, c - side * r, c - nrm3 * r * 0.7]))
    for i in range(SPINE_SEGS):
        for j in range(4):
            j2 = (j + 1) % 4
            a, b = rings[i], rings[i + 1]
            yellow.append(oriented((a[1][j], b[1][j], b[1][j2]), a[0]))
            yellow.append(oriented((a[1][j], b[1][j2], a[1][j2]), a[0]))
    tip = rings[-1][0]
    yellow.append(oriented((rings[-1][1][0], rings[-1][1][1], tip + (tip - rings[-2][0]) * 0.8), rings[-1][0]))
    yellow.append(oriented((rings[-1][1][1], rings[-1][1][2], tip + (tip - rings[-2][0]) * 0.8), rings[-1][0]))
    yellow.append(oriented((rings[-1][1][2], rings[-1][1][3], tip + (tip - rings[-2][0]) * 0.8), rings[-1][0]))
    yellow.append(oriented((rings[-1][1][3], rings[-1][1][0], tip + (tip - rings[-2][0]) * 0.8), rings[-1][0]))
    # pinnules
    for k in range(PINNULES):
        t = 0.2 + 0.8 * (k + 0.5) / PINNULES
        rp, d = at(curve, t)
        c, radial, side = frame(az, rp)
        tang = radial * d[0] + np.array([0.0, d[1], 0.0])
        up = np.cross(side, tang)
        up = unit(up)
        ln = 46.0 * math.sin(math.pi * min(1.0, 0.25 + 0.75 * (t - 0.2) / 0.8) * 0.85) ** 0.7 * (1.0 - 0.45 * t) + 5
        hw = 3.4
        dst = pin.setdefault((min(int(t * ARM_BONES), ARM_BONES - 1), 0.3 < t < 0.8), [])
        for s in (1.0, -1.0):
            out = unit(side * s + tang * 0.45) * ln
            base = [c - tang * hw, c + up * 1.1, c + tang * hw, c - up * 1.1]
            apex = c + out + tang * 6.0
            for j in range(4):
                dst.append(oriented((base[j], base[(j + 1) % 4], apex), c + out * 0.3))


def cup(yellow: list) -> None:
    prof = [(0.0, 18.0), (16.0, 20.0), (30.0, 34.0), (34.0, 48.0), (30.0, CUP_Y - 2), (26.0, CUP_Y),
            (21.0, CUP_Y - 3), (20.0, CUP_Y - 14), (0.0, CUP_Y - 20)]
    sides = 12
    for (r0, y0), (r1, y1), in zip(prof, prof[1:]):
        nr, ny = (y1 - y0), -(r1 - r0)
        for j in range(sides):
            p = [2 * math.pi * (j + e) / sides for e in (0, 1)]

            def v(r, y, ph):
                return np.array([r * math.sin(ph), y, r * math.cos(ph)])

            n3 = np.array([nr * math.sin((p[0] + p[1]) / 2), ny, nr * math.cos((p[0] + p[1]) / 2)])
            quad = [v(r0, y0, p[0]), v(r1, y1, p[0]), v(r1, y1, p[1]), v(r0, y0, p[1])]
            for t in ((quad[0], quad[1], quad[2]), (quad[0], quad[2], quad[3])):
                if np.linalg.norm(np.cross(t[1] - t[0], t[2] - t[0])) < 1e-9:
                    continue
                q = np.cross(t[1] - t[0], t[2] - t[0])
                yellow.append(t if np.dot(q, n3) > 0 else (t[0], t[2], t[1]))


def cirrus(az: float, yellow: list, black: list) -> None:
    """A curled claw: out and down from under the cup, hooking back in at the tip."""
    segs = 12
    pts = []
    for i in range(segs + 1):
        t = i / segs
        if t < 0.65:
            u = t / 0.65
            r, y = 12.0 + 30.0 * u, 26.0 - 24.0 * u
        else:
            a = (t - 0.65) / 0.35 * math.pi * 1.1
            r, y = 42.0 + 10.0 * math.sin(a), 12.0 - 10.0 * math.cos(a)
        pts.append(np.array([math.sin(az) * r, y, math.cos(az) * r]))
    pts = [p + np.array([0.0, 0.0, 0.0]) for p in pts]
    side = np.array([math.cos(az), 0.0, -math.sin(az)])
    rings = []
    for i, p in enumerate(pts):
        d = unit(pts[min(i + 1, segs)] - pts[max(i - 1, 0)])
        n2 = unit(np.cross(d, side))
        r = 4.2 * (1 - 0.7 * i / segs)
        rings.append([p + side * r, p + n2 * r, p - side * r, p - n2 * r])
    for i in range(segs):
        dst = black if (i // 2) % 2 else yellow
        for j in range(4):
            j2 = (j + 1) % 4
            dst.append(oriented((rings[i][j], rings[i + 1][j], rings[i + 1][j2]), pts[i]))
            dst.append(oriented((rings[i][j], rings[i + 1][j2], rings[i][j2]), pts[i]))
    for j in range(4):
        black.append(oriented((rings[-1][j], rings[-1][(j + 1) % 4], pts[-1] + (pts[-1] - pts[-2]) * 0.6), pts[-1]))


def faces(tris: list[tuple]) -> list[bd.Face]:
    return [bd.Face(bd.Wire.make_polygon([bd.Vector(*p) for p in t], close=True)) for t in tris]


def bound(tris: list[tuple], role: str, bind) -> Solid:
    return Solid(bd.Compound(faces(tris)), role, bind, shading="smooth")


def solids() -> tuple[list[Solid], list[Solid], Skeleton]:
    """The star bound to its skeleton, and the same parts unbound."""
    rng = np.random.default_rng(SEED)
    root_y = CUP_Y - 24.0
    bones = [Bone("root", (0.0, root_y, 0.0), (0.0, root_y + 20.0, 0.0))]
    parts: list[tuple] = []          # (yellow or black role, triangles, bind)
    cup_tris: list[tuple] = []
    cup(cup_tris)
    parts.append((YELLOW, cup_tris, Rigid("root")))
    for k in range(ARMS):
        az = 2 * math.pi * (k + 0.5) / ARMS
        length, bend = 215.0 * rng.uniform(0.82, 1.08), rng.uniform(0.85, 1.1)
        spine: list[tuple] = []
        pin: dict = {}
        arm(az, length, bend, spine, pin)
        pts = spine_points(az, arm_curve(length, bend))
        chain = lay_chain(f"a{k}_", pts, ARM_BONES, "root")
        bones += chain
        parts.append((YELLOW, spine, Chain([b.name for b in chain])))
        for (bi, is_black), tris in sorted(pin.items()):
            parts.append((BLACK if is_black else YELLOW, tris, Rigid(chain[bi].name)))
    for k in range(5):
        y: list[tuple] = []
        b: list[tuple] = []
        cirrus(2 * math.pi * k / 5 + 0.3, y, b)
        parts += [(YELLOW, y, Rigid("root")), (BLACK, b, Rigid("root"))]
    skel = Skeleton(bones)
    parts = [p for p in parts if p[1]]
    return ([bound(t, role, bind) for role, t, bind in parts],
            [Solid(bd.Compound(faces(t)), role, shading="smooth") for role, t, _ in parts], skel)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts, static, skel = solids()
    expect_bone_count(skel, SLUG)
    expect(len(skel.bones) == 1 + ARMS * ARM_BONES, f"{len(skel.bones)} bones is not a root plus {ARM_BONES} per arm")
    expect(all(skel.bone(f"a{k}_0").parent == "root" and all(skel.bone(f"a{k}_{i}").parent == f"a{k}_{i - 1}"
                                                           for i in range(1, ARM_BONES)) for k in range(ARMS)),
           "each arm's chain hangs from the root")
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 1.0, f"base on Y=0, lowest point {lo[1]:.2f} mm")
    w, dp = hi[0] - lo[0], hi[2] - lo[2]
    expect(200.0 < w < 300.0 and 200.0 < dp < 300.0, f"about 25 cm across: {w:.0f} x {dp:.0f} mm")
    expect(abs((hi[0] + lo[0]) / 2) < 20.0 and abs((hi[2] + lo[2]) / 2) < 20.0, "centred on X and Z")
    expect(hi[1] < 340.0, f"about as tall as it is wide: {hi[1]:.0f} mm")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "FeatherStar", skeleton=skel)
    static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("FeatherStar")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Feather star: a rigged 25 cm crinoid, ten feathered arms flaring up from a small cup with "
                   "five curled cirri beneath, yellow and black, smooth-shaded. A root bone and a 3-bone chain per arm. "
                   "Base on Y=0, centred on X/Z. No script.",
        "tags": ["feather star", "crinoid", "echinoderm", "organic", "seabed", "rigged", "reef"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(w), round(dp)],
        "stand_out_mm": round(hi[1]),
        "mount": "sits on the floor at Y=0, centred on X/Z; rigged, no behaviour",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's two views (from above and three-quarter, side) and a front."""
    cams = [
        {"name": "concept_primary", "pos": [0.0, 0.55, 0.5], "look_at": [0.0, 0.12, 0.0], "fov": 40.0},
        {"name": "concept_side", "pos": [0.9, 0.15, 0.0], "look_at": [0.0, 0.14, 0.0], "ortho": 0.3},
        {"name": "three_quarter", "pos": [0.38, 0.3, 0.45], "look_at": [0.0, 0.13, 0.0], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
