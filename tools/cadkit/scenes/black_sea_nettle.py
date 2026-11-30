"""Black sea nettle (organics): a static dark jelly, an 80 cm domed bell with a scalloped rim, four long thick frilly
oral arms spiralling beneath (about 3 m) and many long thin trailing tentacles; deep maroon-purple, near black.

Concept #1244: assets/models/organics/black_sea_nettle/concept/. Centred on the origin (the whole animal's bounding
box), Y up, front toward +Z (round, so the front is a convention). Rigid: no skeleton, script or behaviour.

Built like the crystal jelly: hand-made triangle shells, smooth-shaded; the bell a thin double-skinned dome, arms and
tentacles tubes swept along centrelines. Modelled Z-up and turned Y-up at the end. Existing roles only (no new swatch):
bell `organic_cavity` (the darkest), arms and tentacles `creature_shell` (muted rust-red).
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene

SLUG, GROUP = "black_sea_nettle", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000

BELL_R, BELL_H, SKIN = 385.0, 300.0, 12.0    # bell radius (80 cm across), height, wall thickness (mm)
RINGS, SECTORS = 12, 48                       # bell mesh resolution
LOBES, LOBE_AMP = 16, 0.035                   # scallops of the rim, depth as a fraction of the radius
TENTACLES, TENT_LEN, TENT_R = 24, (1800.0, 2800.0), 4.5
ARMS, ARM_LEN, ARM_W = 4, 3000.0, 120.0
BELL, ARM = "organic_cavity", "creature_shell"
SEED = 17


def unit(v: np.ndarray) -> np.ndarray:
    return v / np.linalg.norm(v)


def _orient(tris: list[tuple], t, ref) -> None:
    q = np.cross(t[1] - t[0], t[2] - t[0])
    tris.append(t if np.dot(q, (t[0] + t[1] + t[2]) / 3.0 - ref) > 0 else (t[0], t[2], t[1]))


def dome_point(k: int, j: int, grow: float) -> np.ndarray:
    """Bell surface point at ring k (0 crown .. RINGS rim) and sector j; `grow` moves it along the radius (skin)."""
    t = (math.pi / 2) * k / RINGS
    a = 2 * math.pi * j / SECTORS
    r = (BELL_R + grow) * math.sin(t) ** 0.92 * (1.0 + LOBE_AMP * math.sin(t) ** 6 * math.cos(LOBES * a))
    z = (BELL_H + grow) * (math.cos(t) ** 0.85) - 0.0
    return np.array([r * math.cos(a), r * math.sin(a), z])


def _facing(tris: list[tuple], t: tuple, toward: np.ndarray, inward: bool = False) -> None:
    """Add triangle t with its normal pointing away from (or, `inward`, toward) the point `toward`."""
    c = (t[0] + t[1] + t[2]) / 3.0
    _orient(tris, t, 2 * c - toward if inward else toward)


def bell() -> list[tuple]:
    tris: list[tuple] = []
    outer = [[dome_point(k, j, 0.0) for j in range(SECTORS)] for k in range(RINGS + 1)]
    inner = [[dome_point(k, j, -SKIN) for j in range(SECTORS)] for k in range(RINGS + 1)]
    centre = np.array([0.0, 0.0, BELL_H * 0.4])
    for k in range(RINGS):
        for j in range(SECTORS):
            j2 = (j + 1) % SECTORS
            if k == 0:     # the crown ring collapses to the apex: one triangle, not two
                _facing(tris, (outer[0][j], outer[1][j], outer[1][j2]), centre)
                _facing(tris, (inner[0][j], inner[1][j], inner[1][j2]), centre, True)
                continue
            for t in ((outer[k][j], outer[k + 1][j], outer[k + 1][j2]), (outer[k][j], outer[k + 1][j2], outer[k][j2])):
                _facing(tris, t, centre)
            for t in ((inner[k][j], inner[k + 1][j], inner[k + 1][j2]), (inner[k][j], inner[k + 1][j2], inner[k][j2])):
                _facing(tris, t, centre, True)
    o, i = outer[RINGS], inner[RINGS]
    for j in range(SECTORS):      # the lip joining the two skins at the rim, facing down
        j2 = (j + 1) % SECTORS
        for t in ((o[j], o[j2], i[j]), (i[j], o[j2], i[j2])):
            _facing(tris, t, np.array([0.0, 0.0, 1000.0]))
    return tris


def tube(pts: list[np.ndarray], widths: list[float], thick: list[float], sides: int,
         up: np.ndarray | None = None) -> list[tuple]:
    """A tube of `sides` facets along the polyline, elliptical section (width across `u`, thick across `v`)."""
    tris: list[tuple] = []
    rings, centres = [], []
    for i, p in enumerate(pts):
        d = unit(pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)])
        ref = up if up is not None else np.array([1.0, 0.0, 0.0])
        u = np.cross(d, ref)
        if np.linalg.norm(u) < 1e-6:
            u = np.cross(d, np.array([0.0, 1.0, 0.0]))
        u = unit(u)
        v = unit(np.cross(d, u))
        rings.append([p + u * widths[i] * math.cos(2 * math.pi * s / sides + 0.5) +
                      v * thick[i] * math.sin(2 * math.pi * s / sides + 0.5) for s in range(sides)])
        centres.append(p)
    for i in range(len(pts) - 1):
        mid = (centres[i] + centres[i + 1]) / 2
        for s in range(sides):
            s2 = (s + 1) % sides
            _orient(tris, (rings[i][s], rings[i + 1][s], rings[i + 1][s2]), mid)
            _orient(tris, (rings[i][s], rings[i + 1][s2], rings[i][s2]), mid)
    return tris


def tentacles() -> list[tuple]:
    rng = np.random.default_rng(SEED)
    tris: list[tuple] = []
    steps = 14
    for i in range(TENTACLES):
        a = 2 * math.pi * (i + rng.uniform(-0.3, 0.3)) / TENTACLES
        r0 = rng.uniform(0.8, 0.95) * BELL_R
        length = rng.uniform(*TENT_LEN)
        ph, amp, wl = rng.uniform(0, 6.28), rng.uniform(15.0, 40.0), rng.uniform(1.2, 2.2)
        pts, ws = [], []
        for s_ in range(steps + 1):
            f = s_ / steps
            r = r0 - 0.35 * r0 * f + amp * math.sin(ph + f * wl * math.pi) * f
            pts.append(np.array([r * math.cos(a), r * math.sin(a), -10.0 - length * f]))
            ws.append(max(TENT_R * (1.0 - 0.7 * f), 1.4))
        tris += tube(pts, ws, ws, 3)
    return tris


def oral_arms() -> list[tuple]:
    """Four thick frilly ribbons that twist about the bell's axis as they hang."""
    rng = np.random.default_rng(SEED + 1)
    tris: list[tuple] = []
    steps = 24
    for k in range(ARMS):
        a0 = 2 * math.pi * k / ARMS + 0.4
        ph = rng.uniform(0, 6.28)
        length = ARM_LEN * rng.uniform(0.9, 1.0)
        pts, ws, th = [], [], []
        for s_ in range(steps + 1):
            f = s_ / steps
            a = a0 + 2.2 * math.pi * f
            r = 60.0 + 70.0 * math.sin(math.pi * f) + 25.0 * f
            pts.append(np.array([r * math.cos(a), r * math.sin(a), BELL_H * 0.35 - length * f]))
            ws.append(ARM_W * (1.0 - 0.6 * f) * (1.0 + 0.3 * math.sin(f * 30.0 + ph)))
            th.append(14.0 * (1.0 - 0.4 * f))
        tris += tube(pts, ws, th, 4, up=np.array([0.0, 0.0, 1.0]) * 0 + np.array([1.0, 0.3, 0.0]))
    return tris


def faces(tris: list[tuple]) -> list[bd.Face]:
    return [bd.Face(bd.Wire.make_polygon([bd.Vector(*p) for p in t], close=True)) for t in tris]


def up(shape: bd.Shape) -> bd.Shape:
    """Z-up modelling frame to Y-up."""
    return shape.rotate(axis=bd.Axis.X, angle=-90)


def solids() -> tuple[list[Solid], bd.Shape]:
    parts = {
        BELL: bell(),
        ARM: oral_arms() + tentacles(),
    }
    comps = {role: up(bd.Compound(faces(t))) for role, t in parts.items()}
    lo, hi = bbox_mm(bd.Compound(list(comps.values())))
    shift = bd.Location((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -(lo[2] + hi[2]) / 2))
    out = [Solid(c.moved(shift), role, shading="smooth") for role, c in comps.items()]
    return out, comps[BELL].moved(shift)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts, bell_shape = solids()
    blo, bhi = bbox_mm(bell_shape)
    expect(750.0 <= bhi[0] - blo[0] <= 850.0 and 750.0 <= bhi[2] - blo[2] <= 850.0,
           f"bell {bhi[0] - blo[0]:.0f} x {bhi[2] - blo[2]:.0f} mm across; the arc says about 800")
    expect(220.0 <= bhi[1] - blo[1] <= 340.0, f"bell {bhi[1] - blo[1]:.0f} mm tall; a dome")
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    arms = bbox_mm(bd.Compound([p.shape for p in parts if p.role == ARM]))
    expect(2700.0 <= arms[1][1] - arms[0][1] <= 3300.0, f"oral arms {arms[1][1] - arms[0][1]:.0f} mm long; about 3 m")
    expect(hi[0] - lo[0] <= 1200.0 and hi[2] - lo[2] <= 1200.0,
           f"animal stays slender: {hi[0] - lo[0]:.0f} x {hi[2] - lo[2]:.0f} mm")
    expect(abs(hi[1] + lo[1]) < 1.0 and abs(hi[0] + lo[0]) < 1.0, "centred on the origin")
    expect(bhi[1] > hi[1] - 3.0, "the bell is the top of the animal")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "BlackSeaNettle")
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("BlackSeaNettle")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Black sea nettle, 80 cm across: a near-black maroon domed bell with a scalloped rim, four long thick "
                   "frilly oral arms spiralling to about 3 m and long thin trailing tentacles. Smooth-shaded, static, no script.",
        "tags": ["organic", "jelly", "black sea nettle", "jellyfish", "creature", "dark"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(hi[1] - lo[1]),
        "mount": "centred on the origin, Y up, front toward +Z; static, no script",
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    c = [0.0, 0.0, 0.0]
    cams = [
        {"name": "concept_primary", "pos": [3.0, 1.2, 6.5], "look_at": c, "fov": 40.0},
        {"name": "concept_side", "pos": [0.0, 0.0, 8.0], "look_at": c, "ortho": 4.2},
        {"name": "underside", "pos": [2.0, -4.5, 4.5], "look_at": [0.0, 0.2, 0.0], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
