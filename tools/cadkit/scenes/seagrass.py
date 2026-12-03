"""seagrass: a static seagrass patch (organics, M26). Concept #1230, arc #1446, docs/asset_process.md section 11.

Brief: a dense tuft of long thin flat ribbon blades, about 40 cm tall in a 60 cm patch, rising from a thin sandy base pad
on Y=0, centred on the origin, front toward +Z. Blades vary in height, lean and curve; outer blades arc outward, inner ones
stand upright. Smooth-shaded.

Layout for the rig arc: BLADES lists the blades in three rings (inner, middle, outer); a blade's ring is its index range
(RINGS), and each blade is its own solid, so a rig can group a ring, or a sector of one, onto a shared bone chain.
Modelled Z-up (mm), turned into Y-up at the end. Roles: seagrass_blade and seagrass_blade_olive (fibrous, fibres up; flora_deep and kelp_olive), seagrass_sand
(new role on the existing floor_sand swatch; no new swatch).

Rig (arc #1448): a `root` bone in the sand pad and 18 chains `s<k>_0`..`s<k>_2` of 3 bones hung from it (55 bones): the
inner ring has 4 chains, the middle 6 and the outer 8, each chain laid along the mean line of the 3 or 4 neighbouring
blades it serves. Each blade is skinned along its group's chain; the pad follows `root`. The mesh at rest is the static
patch's. The shared SeaweedSway drives it (chains = "stipes").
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

SLUG, GROUP = "seagrass", "organics"
USES: list[str] = []

H, W = 400.0, 600.0            # patch height and width, mm
TOL_H, TOL_W = 0.02, 0.10
BUDGET = 8000
CREASE = 60.0
STEPS = 9
# (count, root radius, tilt profile start/mid/end deg from vertical, length factor of H, width mm)
RINGS = [(16, 20.0, (3.0, 8.0, 12.0), 1.00, 28.0),
         (24, 55.0, (8.0, 18.0, 26.0), 1.05, 31.0),
         (28, 100.0, (18.0, 34.0, 46.0), 1.0, 32.0)]
GREENS = ["seagrass_blade", "seagrass_blade_olive"]
SAND = "seagrass_sand"
CHAINS = (4, 6, 8)                        # chains per ring (inner, middle, outer)
CHAIN_BONES = 3
MAX_BIND = 300.0                              # far-binding limit, mm: the sand pad (260 mm radius) is bound whole to the root bone
PAD_R, PAD_T = 260.0, 14.0


def vec(*a: float) -> np.ndarray:
    return np.array(a, dtype=float)


def wire(points: list[np.ndarray]) -> bd.Wire:
    return bd.Wire.make_polygon([bd.Vector(*map(float, p)) for p in points], close=True)


def blade(base: np.ndarray, az: float, tilts: list[float], length: float, width: float, sway: float, thick: float = 3.0):
    """A ribbon: a ruled loft of thin rectangles along a curve bending toward azimuth az, wavering sideways by `sway` deg."""
    u = vec(math.cos(math.radians(az)), math.sin(math.radians(az)), 0.0)
    side = vec(-u[1], u[0], 0.0)
    p, wires, line = base.copy(), [], []
    for i in range(STEPS + 1):
        line.append(p.copy())
        s = i / STEPS
        f = s * (len(tilts) - 1)
        k = min(int(f), len(tilts) - 2)
        th = math.radians(tilts[k] + (tilts[k + 1] - tilts[k]) * (f - k))
        yaw = math.radians(sway) * math.sin(s * math.pi * 1.6)
        t = math.sin(th) * (math.cos(yaw) * u + math.sin(yaw) * side) + math.cos(th) * vec(0, 0, 1)
        t /= np.linalg.norm(t)
        w = side - t * np.dot(side, t)
        w /= np.linalg.norm(w)
        nrm = np.cross(t, w)
        nrm /= np.linalg.norm(nrm)
        wd = width * (0.55 + 0.45 * min(1.0, s * 4)) * (math.sqrt(max(0.0, 1.0 - s ** 4)) * 0.85 + 0.15)
        wires.append(wire([p - wd / 2 * w - thick / 2 * nrm, p + wd / 2 * w - thick / 2 * nrm,
                           p + wd / 2 * w + thick / 2 * nrm, p - wd / 2 * w + thick / 2 * nrm]))
        if i < STEPS:
            p = p + t * length / STEPS
    return bd.Solid.make_loft(wires, ruled=True), line


def pad() -> bd.Shape:
    def ring(r: float, z: float) -> bd.Wire:
        return wire([vec(r * (1.0 + 0.12 * math.sin(3 * a + 0.7)) * math.cos(a), 0.8 * r * (1.0 + 0.1 * math.cos(2 * a)) * math.sin(a), z)
                     for a in (math.radians(30.0 * k) for k in range(12))])
    return bd.Solid.make_loft([ring(PAD_R * 0.9, 0.0), ring(PAD_R, PAD_T * 0.5), ring(PAD_R * 0.8, PAD_T)], ruled=True)


def up(shape: bd.Shape) -> bd.Shape:
    return shape.rotate(axis=bd.Axis.X, angle=-90)


def plant(scale: float) -> tuple[list[tuple[bd.Shape, str, int]], list[list[np.ndarray]]]:
    """The parts as (shape, role, group), group -1 being the pad, and each group's blade centrelines (Z-up mm)."""
    parts: list[tuple[bd.Shape, str, int]] = [(pad(), SAND, -1)]
    lines: list[list[np.ndarray]] = [[] for _ in range(sum(CHAINS))]
    for ring, (count, r, tilts, lf, width) in enumerate(RINGS):
        for j in range(count):
            az = 360.0 / count * j + 37.0 * ring + 11.0 * (j % 3)
            h = (j * 5 + ring * 3) % 7 / 6.0                       # 0..1 height variation
            ln = H * lf * scale * (0.72 + 0.28 * h)
            tl = [t * (0.8 + 0.4 * ((j * 3 + ring) % 5) / 4.0) for t in tilts]
            if (j + ring) % 3 == 0:
                tl[-1] *= 0.55                                        # S-curve: some blades straighten at the tip
            rr = r * (0.8 + 0.4 * ((j * 7) % 5) / 4.0)
            base = vec(rr * math.cos(math.radians(az)), 0.8 * rr * math.sin(math.radians(az)), PAD_T * 0.6)
            shape, line = blade(base, az, tl, ln, width * (0.85 + 0.3 * h), 9.0 + 6.0 * (j % 3))
            g = sum(CHAINS[:ring]) + j * CHAINS[ring] // count
            lines[g].append(np.array(line))
            parts.append((shape, GREENS[(j + ring) % 4 == 0], g))
    return parts, lines


def yup(p: np.ndarray, lift: float) -> tuple[float, float, float]:
    """A Z-up modelling point in the final frame of the solids (`up`, then the shift of `lift` mm up)."""
    return (float(p[0]), float(p[2]) + lift, float(-p[1]))


def chain_names(g: int) -> list[str]:
    return [f"s{g}_{i}" for i in range(CHAIN_BONES)]


def solids() -> tuple[list[Solid], list[Solid], Skeleton]:
    """The patch bound to its skeleton, and the same parts unbound."""
    scale = 1.0
    for _ in range(4):  # a fixed number of passes so the mesh cannot flip on float noise
        top = max(bbox_mm(up(s))[1][1] for s, *_ in plant(scale)[0])
        scale = round(scale * H / top, 4)
    parts, lines = plant(scale)
    lift = -min(bbox_mm(up(s))[0][1] for s, *_ in parts)
    bones = [Bone("root", (0.0, 2.0, 0.0), (0.0, PAD_T, 0.0))]
    for g, ls in enumerate(lines):
        mean = np.mean(np.stack(ls), axis=0)
        bones += lay_chain(f"s{g}_", [yup(p, lift) for p in mean], CHAIN_BONES, "root")
    skel = Skeleton(bones)
    bound, static = [], []
    for shape, role, g in parts:
        sh = up(shape).moved(bd.Location((0, lift, 0)))
        bound.append(Solid(sh, role, Rigid("root") if g < 0 else Chain(chain_names(g)), shading="smooth", crease_deg=CREASE))
        static.append(Solid(sh, role, shading="smooth", crease_deg=CREASE))
    return bound, static, skel


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sol, static, skel = solids()
    expect_bone_count(skel, SLUG)
    expect(len(skel.bones) == 1 + sum(CHAINS) * CHAIN_BONES, f"{len(skel.bones)} bones is not a root plus {CHAIN_BONES} per chain")
    lo = [min(bbox_mm(s.shape)[0][i] for s in sol) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in sol) for i in range(3)]
    width = max(hi[0] - lo[0], hi[2] - lo[2])
    expect(abs(lo[1]) < 0.01, f"base on Y=0, not {lo[1]:.2f} mm")
    expect(abs(hi[1] - H) <= TOL_H * H, f"{hi[1]:.0f} mm tall; the brief says {H:.0f} mm +/- 2 %")
    expect(abs(width - W) <= TOL_W * W, f"{width:.0f} mm across; the brief says {W:.0f} mm +/- 10 %")
    expect(lo[0] < 0.0 < hi[0] and lo[2] < 0.0 < hi[2], f"bounds enclose the origin: x {lo[0]:.0f}..{hi[0]:.0f}, z {lo[2]:.0f}..{hi[2]:.0f}")
    for s in sol:
        expect(s.shape.is_valid and s.shape.volume > 0.0, "every part is a valid solid")
    rep = export_solids_glb(sol, d / f"{SLUG}.glb", "Seagrass", skeleton=skel)
    static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND, static_mm=static_pos)
    tris = rep["triangles"]
    expect(tris <= BUDGET, f"{tris} triangles; the budget is {BUDGET}")
    s = Scene("Seagrass")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Seagrass patch, 40 cm tall in a 60 cm patch: a dense tuft of long thin ribbon blades (inner upright, outer "
                   "arcing outward) on a thin sand pad. Rigged: a root bone and 18 three-bone chains. Smooth-shaded; no script.",
        "tags": ["organic", "seagrass", "flora", "rigged", "blades"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0], 1), round(hi[2] - lo[2], 1)],
        "stand_out_mm": round(hi[1], 1),
        "mount": "sand pad on Y=0, centred on X/Z at the origin; blades stand up, front toward +Z; rigged, no behaviour",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    c = [0.0, 0.2, 0.0]
    cams = [
        {"name": "concept_primary", "pos": [0.5, 0.5, 1.6], "look_at": c, "fov": 40.0},
        {"name": "concept_front", "pos": [0.0, 0.2, 2.2], "look_at": c, "ortho": 0.75},
        {"name": "concept_side", "pos": [2.2, 0.2, 0.0], "look_at": c, "ortho": 0.75},
        {"name": "top", "pos": [0.0, 2.0, 0.05], "look_at": [0.0, 0.0, 0.0], "ortho": 0.75},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
