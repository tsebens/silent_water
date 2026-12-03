"""sea_anemone: a rigged sea anemone (organics, M20 experiment). No script, no behaviour.

Rig: a 2-bone column (`col_0`, `col_1`) from the base disc to the crown, and an angular sector bone `s<ring>_<k>` per
sector of each ring, parented to `col_1`. Each tentacle is weighted to its sector bone and blended with the neighbouring
sector by angle. The base disc is bound to `col_0` alone, whose head sits on the disc top, so nothing below it follows `col_1`.

Brief (#773, #783): about 15 cm tall, crown about 15 cm across; a flared dark-teal column on a chamfered disc base, and a
crown of roughly 60-100 short blunt pale-teal hexagonal-prism tentacles in 4-5 concentric rings, the inner ring upright
and the outer rings splayed outward. Smooth-shaded (M28.18; the hexagonal tentacles are 60 degrees between flats, so CREASE is raised above that).
Two palette roles, per asset: sea_anemone_column, sea_anemone_tentacle (gelatinous surface, the legacy anemone_* swatches).

Frame (the brief's, not the organics default): base on the floor at Y=0, bounds centred on X/Z, radially symmetric about
Y. Modelled Z-up (prisms stand along +Z) and turned into Y-up at the end.

Parametric: RINGS lists (tentacles, ring radius, lean from vertical, length) per ring, and TENT_SIDES, TENT_R set the
tentacle, so other organics with repeated limbs can reuse `tentacle` and `ring`.
"""
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb, prism, surfaces
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, Weighted, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count

SLUG, GROUP = "sea_anemone", "organics"
USES: list[str] = []

CREASE = 70.0                                  # smooth-normal crease angle: hexagon flats meet at 60 degrees
SIDES = 16                                      # column and base facets
BASE_R, BASE_H, BASE_CHAMFER = 44.0, 8.0, 3.0   # chamfered disc base
FOOT_R, WAIST_R, COLLAR_R = 34.0, 30.0, 40.0    # column radii to the corners: foot, waist, collar
FOOT_Z, WAIST_Z, COLLAR_Z = 12.0, 56.0, 98.0     # where each radius sits
DISC_R, DISC_H = 46.0, 5.0                      # the oral disc on the collar
# per ring: (count, radius on the disc, lean from vertical in degrees, length), inner to outer
RINGS = [(6, 8.0, 0.0, 48.0), (10, 18.0, 18.0, 44.0), (14, 28.0, 36.0, 40.0), (20, 37.0, 52.0, 38.0), (26, 44.0, 68.0, 36.0)]
RING_PHASE = [0.0, 0.5, 0.0, 0.5, 0.0]          # each ring's offset, in steps of its own spacing
TENT_SIDES, TENT_R, TENT_TIP = 6, 2.7, 1.0      # hexagonal prism, to the corners; the tip chamfer keeps it blunt
HEIGHT, CROWN = 150.0, 150.0
TENT_RANGE = (60, 100)
SECTORS = [2, 3, 4, 5, 6]                       # sector bones per ring, inner to outer
STATIC_TRIANGLES = 2716                         # the unrigged anemone, unchanged by the rig
MAX_BIND_MM = 80.0
SECTOR_BONE_LEN = 30.0


def frustum(sides: int, r0: float, r1: float, z0: float, z1: float) -> bd.Shape:
    """A faceted cone section from radius r0 at z0 to r1 at z1 (same side count, same flats)."""
    def poly(r: float, z: float) -> bd.Wire:
        pts = [(r * math.cos(math.radians(360.0 / sides * (i + 0.5))), r * math.sin(math.radians(360.0 / sides * (i + 0.5))), z)
               for i in range(sides)]
        return bd.Wire.make_polygon([bd.Vector(*p) for p in pts], close=True)
    return bd.Solid.make_loft([poly(r0, z0), poly(r1, z1)], ruled=True)


def tentacle(length: float) -> bd.Shape:
    """One blunt hexagonal-prism tentacle along +Z from the origin."""
    return prism(TENT_SIDES, TENT_R, length, chamfer_top=TENT_TIP, rotation_deg=0.0)


def ring(count: int, radius: float, lean_deg: float, length: float, phase: float, z: float) -> list[bd.Shape]:
    """`count` tentacles on a circle of `radius` at height z, leaning outward by lean_deg."""
    out = []
    for i in range(count):
        ang = 360.0 / count * (i + phase)
        t = tentacle(length).moved(bd.Location((0, 0, -1.0)))                    # sunk 1 mm into the disc
        t = t.rotate(axis=bd.Axis.Y, angle=lean_deg)                              # lean toward +X
        t = t.moved(bd.Location((radius, 0, z)))
        out.append(t.rotate(axis=bd.Axis.Z, angle=ang))
    return out


def up(shape: bd.Shape) -> bd.Shape:
    """Z-up modelling frame to Y-up: +Z becomes +Y."""
    return shape.rotate(axis=bd.Axis.X, angle=-90)


def yup(p: tuple[float, float, float]) -> tuple[float, float, float]:
    """A point in the Z-up modelling frame, in the Y-up frame (the same turn as `up`)."""
    return (p[0], p[2], -p[1])


def sector_name(ring_i: int, k: int) -> str:
    return f"s{ring_i + 1}_{k}"


def sector_weights(ring_i: int, angle_deg: float) -> dict[str, float]:
    """A tentacle at `angle_deg` on its ring: its own sector's bone, and the nearer neighbour's by how far it is from the
    sector's centre (nothing at the centre, half at the boundary between two sectors)."""
    n = SECTORS[ring_i]
    width = 360.0 / n
    u = (angle_deg % 360.0) / width - 0.5                     # sector k's centre is at u = k
    k = int(math.floor(u + 0.5 + 1e-9)) % n
    off = u - round(u)
    if abs(off) < 1e-6:
        return {sector_name(ring_i, k): 1.0}
    other = (k + (1 if off > 0 else -1)) % n
    if abs(abs(off) - 0.5) < 1e-6:                            # on the boundary: u is half-way between two centres
        k = int(math.floor(u)) % n
        return {sector_name(ring_i, k): 0.5, sector_name(ring_i, (k + 1) % n): 0.5}
    return {sector_name(ring_i, k): 1.0 - abs(off), sector_name(ring_i, other): abs(off)}


def skeleton(z_top: float) -> Skeleton:
    """`col_0` from the disc top to the column's middle, `col_1` to the crown; a bone per sector, parented to `col_1`."""
    line = [yup((0.0, 0.0, BASE_H)), yup((0.0, 0.0, z_top))]
    bones = lay_chain("col_", line, 2)
    for ri, (_, r, lean, length) in enumerate(RINGS):
        n = SECTORS[ri]
        for k in range(n):
            a = math.radians(360.0 / n * (k + 0.5))
            d = (math.sin(math.radians(lean)) * math.cos(a), math.sin(math.radians(lean)) * math.sin(a), math.cos(math.radians(lean)))
            head = (r * math.cos(a), r * math.sin(a), z_top)
            tail = tuple(h + SECTOR_BONE_LEN * x for h, x in zip(head, d))
            bones.append(Bone(sector_name(ri, k), yup(head), yup(tail), "col_1"))
    return Skeleton(bones)


def solids() -> tuple[list[Solid], Skeleton, list[Solid], int]:
    base = prism(SIDES, BASE_R, BASE_H, chamfer_top=BASE_CHAMFER, rotation_deg=180.0 / SIDES)
    column = (frustum(SIDES, FOOT_R, FOOT_R, BASE_H - 1.0, FOOT_Z) + frustum(SIDES, FOOT_R, WAIST_R, FOOT_Z, WAIST_Z)
              + frustum(SIDES, WAIST_R, COLLAR_R, WAIST_Z, COLLAR_Z))
    disc = at(frustum(SIDES, COLLAR_R, DISC_R, COLLAR_Z - 0.01, COLLAR_Z + DISC_H), 0, 0, 0)
    body = base + column + disc
    z_top = COLLAR_Z + DISC_H
    tents: list[bd.Shape] = []
    blends: list[dict[str, float]] = []
    for ri, ((n, r, lean, length), ph) in enumerate(zip(RINGS, RING_PHASE)):
        tents += ring(n, r, lean, length, ph, z_top)
        blends += [sector_weights(ri, 360.0 / n * (i + ph)) for i in range(n)]
    count = len(tents)
    crown = bd.Compound(tents)

    blo, bhi = bbox_mm(up(body))
    tlo, thi = bbox_mm(up(crown))
    lo = tuple(min(a, b) for a, b in zip(blo, tlo))
    hi = tuple(max(a, b) for a, b in zip(bhi, thi))
    expect(abs(lo[1]) < 0.01, f"base on Y=0, not {lo[1]:.2f}")
    expect(HEIGHT * 0.95 <= hi[1] <= HEIGHT * 1.05, f"anemone {hi[1]:.1f} mm tall; the brief says 150 +/-5%")
    w, d = hi[0] - lo[0], hi[2] - lo[2]
    expect(0.9 * CROWN <= w <= 1.1 * CROWN and 0.9 * CROWN <= d <= 1.1 * CROWN, f"crown {w:.0f} x {d:.0f} mm; the brief says about 150")
    expect(abs(lo[0] + hi[0]) <= 3.0 and abs(lo[2] + hi[2]) <= 3.0,
           f"bounds centred on X/Z, not {(lo[0] + hi[0]) / 2:.1f}, {(lo[2] + hi[2]) / 2:.1f}")
    expect(TENT_RANGE[0] <= count <= TENT_RANGE[1], f"{count} tentacles; the brief says 60-100")
    expect(4 <= len(RINGS) <= 5, f"{len(RINGS)} rings; the brief says 4-5")
    expect(RINGS[0][2] == 0.0 and all(a[2] < b[2] for a, b in zip(RINGS, RINGS[1:])), "inner ring upright, each ring more splayed than the last")
    expect(abs(w - d) <= 4.0, f"crown {w:.1f} x {d:.1f} mm: not round")
    # radial symmetry about Y: every ring is n-fold, so tentacle centroid sits on the axis and the column is a regular prism
    cx = sum((t.bounding_box().min.X + t.bounding_box().max.X) / 2 for t in tents) / count
    cy = sum((t.bounding_box().min.Y + t.bounding_box().max.Y) / 2 for t in tents) / count
    expect(math.hypot(cx, cy) <= 1.0, f"tentacle centroid {math.hypot(cx, cy):.2f} mm off the axis: not radially symmetric")
    expect(len(body.solids()) == 1, "base, column and disc are one solid")

    skel = skeleton(z_top)
    expect(len(RINGS) == len(SECTORS), f"{len(SECTORS)} sector counts for {len(RINGS)} rings")
    expect(len(skel.bones) == 2 + sum(SECTORS), f"{len(skel.bones)} bones; expected 2 column + {sum(SECTORS)} sector bones")
    expect(skel.names()[:2] == ["col_0", "col_1"] and skel.bone("col_1").parent == "col_0" and skel.bone("col_0").parent is None,
           "the column is a chain of 2 bones")
    for ri in range(len(RINGS)):
        names = [sector_name(ri, k) for k in range(SECTORS[ri])]
        expect(all(skel.bone(n).parent == "col_1" for n in names), f"ring {ri + 1}'s sector bones hang from the top column bone")
    expect(abs(skel.bone("col_0").head[1] - BASE_H) < 0.01, "col_0 begins on the base disc's top, so the disc is below every blend")
    expect(skel.bone("col_1").tail[1] == z_top, "the column ends at the crown")
    for b in blends:
        expect(abs(sum(b.values()) - 1.0) < 1e-6 and 1 <= len(b) <= 2, f"a tentacle's blend is one or two sector bones: {b}")

    body_y = up(body)
    tent_solids = [Solid(up(t), "sea_anemone_tentacle", Weighted(b), shading="smooth", crease_deg=CREASE) for t, b in zip(tents, blends)]
    bound = [Solid(body_y, "sea_anemone_column", Chain(["col_0", "col_1"]), shading="smooth", crease_deg=CREASE)] + tent_solids
    static = [Solid(body_y, "sea_anemone_column", shading="smooth", crease_deg=CREASE),
              Solid(up(crown), "sea_anemone_tentacle", shading="smooth", crease_deg=CREASE)]
    return bound, skel, static, count


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    bound, skel, static, count = solids()
    expect_bone_count(skel, SLUG)
    rep = export_solids_glb(bound, d / f"{SLUG}.glb", "SeaAnemoneBody", skeleton=skel)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris == STATIC_TRIANGLES, f"{tris} triangles; the static anemone has {STATIC_TRIANGLES}")
    expect(tris <= 8000, f"{tris} triangles; the arc allows 8000")
    s = Scene("SeaAnemone")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": f"Sea anemone, 15 cm tall and across: flared dark-teal faceted column on a chamfered disc base, crowned by {count} short "
                   "blunt pale-teal hexagonal tentacles in 5 rings, upright inside and splayed outside. Rigged: a 2-bone column and "
                   f"{sum(SECTORS)} sector bones (s<ring>_<k>) at the crown. No script.",
        "tags": ["organic", "anemone", "sea anemone", "creature", "rigged", "tentacles"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [CROWN, CROWN],
        "stand_out_mm": HEIGHT,
        "mount": "base on Y=0, centred on X/Z, radially symmetric about Y; no behaviour",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the five concept viewpoints, from the brief's views."""
    import json
    c = [0.0, 0.07, 0.0]
    cams = [
        {"name": "concept_primary", "pos": [0.17, 0.2, 0.3], "look_at": c, "fov": 40.0},
        {"name": "concept_front", "pos": [0.0, 0.07, 1.0], "look_at": c, "ortho": 0.2},
        {"name": "concept_side", "pos": [1.0, 0.07, 0.0], "look_at": c, "ortho": 0.2},
        {"name": "concept_top", "pos": [0.0, 1.0, 0.0001], "look_at": [0.0, 0.0, 0.0], "ortho": 0.2},
        {"name": "concept_bottom", "pos": [0.0, -1.0, 0.0001], "look_at": [0.0, 0.0, 0.0], "ortho": 0.2},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
