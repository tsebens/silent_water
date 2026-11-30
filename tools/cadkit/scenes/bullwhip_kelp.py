"""bullwhip_kelp: a static bullwhip kelp plant (organics, M26). Concept #1228, arc #1436, docs/asset_process.md section 11.

Brief: a small holdfast with its base on Y=0, one long thin whip-like stipe about 10 m tall, a single round float bulb at
the top and a spray of long strap blades streaming from the bulb (to +X, drooping). Smooth-shaded, olive-brown.

Frame: the holdfast centred on X/Z at the origin, base on Y=0; the stipe stands nearly straight up with a slight sway
toward -X, the blades stream toward +X. Modelled Z-up (mm) and turned into Y-up at the end. Roles, all existing:
seaweed_stipe (holdfast and roots), kelp_olive (stipe, bulb, most blades), kelp_gold (some blades). No new swatch.
Rigid: no skeleton, script or behaviour.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb, prism
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "bullwhip_kelp", "organics"
USES: list[str] = []

H = 10000.0                    # total height, mm
TOL = 0.01
BUDGET = 8000
BULB_R = 300.0
STIPE_R0, STIPE_R1 = 38.0, 20.0
STIPE_STEPS = 20
STIPE_SIDES = 6
BLADES = 15
BLADE_STEPS = 12
CREASE = 70.0


def vec(*a: float) -> np.ndarray:
    return np.array(a, dtype=float)


def centreline(base: np.ndarray, az: float, tilts: list[float], length: float, steps: int):
    """Points of a bent line in the vertical plane at azimuth az, tilt (from vertical, toward the azimuth) interpolated
    through `tilts`; returns the points and each segment's tangent."""
    u = vec(math.cos(math.radians(az)), math.sin(math.radians(az)), 0.0)
    pts, tans = [base.copy()], []
    for i in range(steps):
        f = (i + 0.5) / steps * (len(tilts) - 1)
        k = min(int(f), len(tilts) - 2)
        th = math.radians(tilts[k] + (tilts[k + 1] - tilts[k]) * (f - k))
        t = math.sin(th) * u + math.cos(th) * vec(0, 0, 1)
        tans.append(t)
        pts.append(pts[-1] + t * length / steps)
    return pts, tans


def wire(points: list[np.ndarray]) -> bd.Wire:
    return bd.Wire.make_polygon([bd.Vector(*map(float, p)) for p in points], close=True)


def tube(pts, tans, r0: float, r1: float, sides: int = STIPE_SIDES) -> bd.Shape:
    """A tapered polygonal rope along the points: a ruled loft of rings square to the line."""
    wires = []
    for i, p in enumerate(pts):
        t = tans[0] if i == 0 else tans[-1] if i == len(tans) else (tans[i - 1] + tans[i]) / 2
        t = t / np.linalg.norm(t)
        ref = vec(0, 1, 0) if abs(t[1]) < 0.9 else vec(1, 0, 0)
        a = np.cross(t, ref)
        a /= np.linalg.norm(a)
        b = np.cross(t, a)
        r = r0 + (r1 - r0) * i / (len(pts) - 1)
        ang = 360.0 / sides
        wires.append(wire([p + r * (math.cos(math.radians(ang * k)) * a + math.sin(math.radians(ang * k)) * b) for k in range(sides)]))
    return bd.Solid.make_loft(wires, ruled=True)


def blade(pts, tans, az: float, twist: float, width: float, thick: float, ruffle: float = 0.25) -> bd.Shape:
    """A wrinkled strap: a ruled loft of thin rectangles along the line, narrow at both ends, edges swinging alternately."""
    n = len(pts)
    v = vec(-math.sin(math.radians(az)), math.cos(math.radians(az)), 0.0)
    wires = []
    for i, p in enumerate(pts):
        s = i / (n - 1)
        t = tans[min(i, len(tans) - 1)]
        b = np.cross(t, v)
        b /= np.linalg.norm(b)
        w = v * math.cos(math.radians(twist * s)) + b * math.sin(math.radians(twist * s))
        w /= np.linalg.norm(w)
        nrm = np.cross(t, w)
        nrm /= np.linalg.norm(nrm)
        wd = max(width * 0.3, width * math.sin(math.pi * (0.1 + 0.9 * s ** 0.8)) ** 0.5)
        sign = 1.0 if i % 2 == 0 else -1.0
        left, right = wd / 2 * (1 + sign * ruffle), wd / 2 * (1 - sign * ruffle)
        h = thick / 2
        wires.append(wire([p - left * w - h * nrm, p + right * w - h * nrm, p + right * w + h * nrm, p - left * w + h * nrm]))
    return bd.Solid.make_loft(wires, ruled=True)


def bladder(centre: np.ndarray, r: float) -> bd.Shape:
    wires = []
    for lat in (-70, -35, 0, 35, 70):
        rr, z = r * math.cos(math.radians(lat)), r * math.sin(math.radians(lat))
        wires.append(wire([centre + vec(rr * math.cos(math.radians(45 * (k + .5))), rr * math.sin(math.radians(45 * (k + .5))), 1.25 * z) for k in range(8)]))
    return bd.Solid.make_loft(wires, ruled=True)


def up(shape: bd.Shape) -> bd.Shape:
    return shape.rotate(axis=bd.Axis.X, angle=-90)



def plant(stipe_h: float):
    parts: list[tuple[bd.Shape, str]] = []
    parts.append((prism(8, 260.0, 90.0, chamfer_top=40.0, rotation_deg=22.5), "seaweed_stipe"))
    for i in range(7):
        az = 360.0 / 7 * i + 15.0 * (i % 2)
        rl = 330.0 + 90.0 * (i % 3)
        base = vec(60.0 * math.cos(math.radians(az)), 60.0 * math.sin(math.radians(az)), 60.0)
        pts, tans = centreline(base, az, [70.0, 105.0, 150.0], rl, 6)
        parts.append((tube(pts, tans, 26.0, 8.0, sides=5), "seaweed_stipe"))
    # the whip: starts upright, bows slightly toward -X (tilt measured toward azimuth 180)
    pts, tans = centreline(vec(0, 0, 80.0), 180.0, [3.0, 7.0, 2.0, -2.0], stipe_h, STIPE_STEPS)
    parts.append((tube(pts, tans, STIPE_R0, STIPE_R1), "kelp_olive"))
    top = pts[-1]
    centre = top + vec(0, 0, BULB_R * 0.8)
    parts.append((bulb(centre, BULB_R), "kelp_olive"))
    # blades: from the bulb's crown, arching up, over toward +X and hanging
    for j in range(BLADES):
        az = -20.0 + 40.0 * ((j * 7) % BLADES) / (BLADES - 1)
        length = 7000.0 + 3200.0 * ((j * 5) % 7) / 6.0
        w = 170.0 + 80.0 * ((j * 3) % 4) / 3.0
        t0 = 40.0 + 14.0 * (j % 3)
        start = centre + vec(0, 0, BULB_R * 0.45) + vec(math.cos(math.radians(az)), math.sin(math.radians(az)), 0) * BULB_R * 0.35
        bp, bt = centreline(start, az, [t0, 85.0, 150.0, 170.0 + 3.0 * (j % 3), 177.0], length, BLADE_STEPS)
        parts.append((blade(bp, bt, az, 25.0 + 30.0 * (j % 3), w, 14.0, ruffle=0.12), "kelp_gold" if j % 4 == 3 else "kelp_olive"))
    return parts


def bulb(centre: np.ndarray, r: float) -> bd.Shape:
    wires = []
    for lat in (-80, -60, -30, 0, 30, 60, 80):
        rr, z = r * math.cos(math.radians(lat)), r * math.sin(math.radians(lat))
        wires.append(wire([centre + vec(rr * math.cos(math.radians(30 * (k + .5))), rr * math.sin(math.radians(30 * (k + .5))), 1.1 * z) for k in range(12)]))
    return bd.Solid.make_loft(wires, ruled=True)


def solids() -> list[Solid]:
    sh = 1.0
    stipe_h = 8800.0
    for _ in range(3):  # fitted a fixed number of passes so the mesh cannot flip on float noise
        parts = plant(stipe_h)
        top = max(bbox_mm(up(s))[1][1] for s, _ in parts)
        low = min(bbox_mm(up(s))[0][1] for s, _ in parts)
        stipe_h = round(stipe_h + (H - (top - low)), 2)
    parts = plant(stipe_h)
    lift = -min(bbox_mm(up(s))[0][1] for s, _ in parts)
    return [Solid(up(s).moved(bd.Location((0, lift, 0))), role, shading="smooth", crease_deg=CREASE) for s, role in parts]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sol = solids()
    lo = [min(bbox_mm(s.shape)[0][i] for s in sol) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in sol) for i in range(3)]
    expect(abs(lo[1]) < 0.01, f"base on Y=0, not {lo[1]:.2f} mm")
    expect(abs(hi[1] - H) <= TOL * H, f"{hi[1]:.0f} mm tall; the brief says {H:.0f} mm +/- 1 %")
    expect(lo[0] < 0.0 < hi[0] and lo[2] < 0.0 < hi[2], f"bounds enclose the origin: x {lo[0]:.0f}..{hi[0]:.0f}, z {lo[2]:.0f}..{hi[2]:.0f}")
    for s in sol:
        expect(s.shape.is_valid and s.shape.volume > 0.0, "every part is a valid solid")
    rep = export_solids_glb(sol, d / f"{SLUG}.glb", "BullwhipKelp")
    tris = rep["triangles"]
    expect(tris <= BUDGET, f"{tris} triangles; the budget is {BUDGET}")
    s = Scene("BullwhipKelp")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Bullwhip kelp, 10 m tall: a small holdfast on the floor, one long thin olive stipe, a single round float "
                   "bulb at the top and a spray of long strap blades streaming from it toward +X. Static, smooth-shaded; no script.",
        "tags": ["organic", "kelp", "bullwhip_kelp", "flora", "rigid", "stipe", "bulb"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0], 1), round(hi[2] - lo[2], 1)],
        "stand_out_mm": round(hi[1], 1),
        "mount": "holdfast on Y=0, centred on X/Z at the origin; stands straight up, blades stream toward +X; no behaviour",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    c = [1.5, H / 2000.0 * 0.95, 0.0]
    cams = [
        {"name": "concept_primary", "pos": [4.0, 5.0, 24.0], "look_at": c, "fov": 40.0},
        {"name": "concept_front", "pos": [1.5, 5.0, 30.0], "look_at": c, "ortho": 11.5},
        {"name": "concept_side", "pos": [30.0, 5.0, 0.0], "look_at": c, "ortho": 11.5},
        {"name": "crown", "pos": [3.0, 9.5, 8.0], "look_at": [0.5, 9.0, 0.0], "fov": 45.0},
        {"name": "base", "pos": [0.8, 0.6, 1.4], "look_at": [0.0, 0.2, 0.0], "fov": 45.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
