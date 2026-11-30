"""squid: a smooth-shaded squid about 0.50 m long, tentacle tips to mantle tip (organics; M27.1, concept #1238). No script. Rigged (M27.2).

Brief: torpedo mantle, two triangular tail fins, a head with two large eyes, eight short arms and two longer tentacles
with clubbed tips. Centred on the origin (bounding box), Y up, front (arms) toward +Z, mantle tip toward -Z. Pale
reddish. Roles: `squid_skin` (new role on the existing `life_peach` swatch: mantle, head, arms, tentacle stalks),
`squid_fin` (new role on the existing `life_coral`: the fins and tentacle clubs) and `octopus_eye` (the pupils). No new swatch.

The mantle and head are ruled lofts of elliptical rings sampled every ~25 mm from a Catmull-Rom curve through
SECTIONS, so the silhouette is smooth. Arms and tentacles are tapered cones splayed slightly outward.
"""
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene

SLUG, GROUP = "squid", "organics"
USES: list[str] = []
LENGTH = 500.0
MAX_TRIANGLES = 8000
SKIN, FIN = "squid_skin", "squid_fin"
# (z, half height, half width), mantle tip to the head's front (mm, before centring)
SECTIONS = [(-230.0, 2.0, 2.0), (-200.0, 14.0, 17.0), (-150.0, 28.0, 35.0), (-90.0, 36.0, 44.0), (-20.0, 38.0, 46.0),
            (40.0, 33.0, 38.0), (55.0, 26.0, 28.0), (85.0, 30.0, 33.0), (110.0, 25.0, 27.0), (125.0, 14.0, 15.0)]
RING = 14
STEP = 30.0
FIN_T = 7.0
FIN_PTS = [(30.0, -110.0), (112.0, -205.0), (28.0, -226.0)]        # (x, z), right fin; mirrored for the left
EYE_X, EYE_Y, EYE_Z, EYE_R = 31.0, 4.0, 88.0, 15.0
ARM_N, ARM_R, ARM_Z, ARM_L = 8, 16.0, 112.0, 95.0
TENT_Z, TENT_L, CLUB_L = 112.0, 118.0, 40.0
SPLAY = 9.0
MAX_BIND_MM = 250.0                              # the mantle blends over its 270 mm toward the head
ARM_BONES = 2                                  # bones per arm
TENT_BONES = 3                                 # two along the stalk, one for the club
FIN_BONE = {1: "fin_l", -1: "fin_r"}           # +X is left
TENT_BONE = {1: "tentacle_l", -1: "tentacle_r"}
ARM_PREFIXES = [f"arm_{k}_" for k in range(ARM_N)]


def _cr(p0: float, p1: float, p2: float, p3: float, t: float) -> float:
    return 0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3)


def _section(z: float) -> tuple[float, float]:
    s = SECTIONS
    for i in range(len(s) - 1):
        if s[i][0] <= z <= s[i + 1][0]:
            a, b = s[max(i - 1, 0)], s[min(i + 2, len(s) - 1)]
            t = (z - s[i][0]) / (s[i + 1][0] - s[i][0])
            return (max(_cr(a[1], s[i][1], s[i + 1][1], b[1], t), 1.0),
                    max(_cr(a[2], s[i][2], s[i + 1][2], b[2], t), 1.0))
    raise ValueError(f"z {z} is outside the body")


def _body() -> bd.Shape:
    a, b = SECTIONS[0][0], SECTIONS[-1][0]
    n = int((b - a) / STEP)
    rings = []
    for i in range(n + 1):
        z = a + (b - a) * i / n
        hh, hw = _section(z)
        pts = [bd.Vector(hw * math.cos(2 * math.pi * k / RING), hh * math.sin(2 * math.pi * k / RING), z) for k in range(RING)]
        rings.append(bd.Wire.make_polygon(pts, close=True))
    return bd.Solid.make_loft(rings, ruled=True)


def _fin(side: int) -> bd.Shape:
    face = bd.Face(bd.Wire.make_polygon([bd.Vector(side * x, 0, z) for x, z in FIN_PTS], close=True))
    return at(bd.extrude(face, amount=FIN_T, dir=(0, 1, 0)), y=-FIN_T / 2)


def _limb(x: float, y: float, z: float, r0: float, r1: float, length: float, ax: float, ay: float) -> bd.Shape:
    """A tapered cone from (x, y, z) pointing along +Z, tilted by `ax`/`ay` degrees (about X, about Y)."""
    cone = bd.Cone(r0, r1, length, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN))
    return at(cone, x=x, y=y, z=z, rx=ax, ry=ay)


def _arm_dir(k: int) -> tuple[float, float, float]:
    th = 2 * math.pi * k / ARM_N + math.pi / 8
    ax, ay = -SPLAY * math.sin(th), SPLAY * math.cos(th)
    return (math.sin(math.radians(ay)), -math.sin(math.radians(ax)), math.cos(math.radians(ax)) * math.cos(math.radians(ay)))


def _skeleton(d: list[float]) -> Skeleton:
    """The squid's bones in the final (centred) frame: `mantle` (root, tip to head), `head` (its child), a bone per
    fin, two bones per arm and three per tentacle (the last is the club)."""
    def p(x: float, y: float, z: float) -> tuple[float, float, float]:
        return (x + d[0], y + d[1], z + d[2])
    z_head, z_front = SECTIONS[4][0] + 60.0, SECTIONS[-1][0]
    bones = [Bone("mantle", p(0, 0, SECTIONS[0][0]), p(0, 0, z_head)), Bone("head", p(0, 0, z_head), p(0, 0, z_front), "mantle")]
    for side in (1, -1):
        root = (side * FIN_PTS[0][0], 0.0, FIN_PTS[0][1] - 30.0)
        bones.append(Bone(FIN_BONE[side], p(*root), p(side * FIN_PTS[1][0], 0.0, FIN_PTS[1][1]), "mantle"))
    for k in range(ARM_N):
        th = 2 * math.pi * k / ARM_N + math.pi / 8
        a = np.array([ARM_R * math.cos(th), ARM_R * math.sin(th) * 0.9, ARM_Z])
        pts = [a, a + ARM_L * np.array(_arm_dir(k))]
        bones += lay_chain(ARM_PREFIXES[k], [p(*q) for q in pts], ARM_BONES, "head")
    for side in (1, -1):
        x = side * 8.0
        xc = x + side * math.tan(math.radians(3.0)) * TENT_L
        pts = [(x, 6.0, TENT_Z), (xc, 6.0, TENT_Z + TENT_L), (xc, 6.0, TENT_Z + TENT_L + CLUB_L - 2.0)]
        bones += lay_chain(TENT_BONE[side] + "_", [p(*q) for q in pts], TENT_BONES, "head")
    return Skeleton(bones)


def solids() -> tuple[list[Solid], Skeleton, list[Solid]]:
    """(bound solids, the skeleton, the same solids unbound)."""
    mantle_chain = Chain(["mantle", "head"])
    parts: list[tuple[bd.Shape, str, object]] = [(_body(), SKIN, mantle_chain)]
    for side in (1, -1):
        parts.append((_fin(side), FIN, Rigid(FIN_BONE[side])))
    for k in range(ARM_N):
        th = 2 * math.pi * k / ARM_N + math.pi / 8
        c, s = math.cos(th), math.sin(th)
        parts.append((_limb(ARM_R * c, ARM_R * s * 0.9, ARM_Z, 8.0, 2.0, ARM_L, -SPLAY * s, SPLAY * c), SKIN,
                      Chain([f"{ARM_PREFIXES[k]}{i}" for i in range(ARM_BONES)])))
    for side in (1, -1):
        tent = Chain([f"{TENT_BONE[side]}_{i}" for i in range(TENT_BONES)])
        x = side * 8.0
        parts.append((_limb(x, 6.0, TENT_Z, 5.0, 3.0, TENT_L, 0.0, side * 3.0), SKIN, tent))
        zc = TENT_Z + TENT_L
        xc = x + side * math.tan(math.radians(3.0)) * TENT_L
        parts.append((_limb(xc, 6.0, zc - 2.0, 3.0, 12.5, CLUB_L * 0.4, 0.0, 0.0), FIN, tent))
        parts.append((_limb(xc, 6.0, zc - 2.0 + CLUB_L * 0.4, 12.5, 1.5, CLUB_L * 0.6, 0.0, 0.0), FIN, tent))
        parts.append((at(bd.Sphere(EYE_R), x=side * EYE_X, y=EYE_Y, z=EYE_Z), SKIN, Rigid("head")))
        parts.append((at(bd.Sphere(EYE_R * 0.62), x=side * (EYE_X + EYE_R * 0.55), y=EYE_Y, z=EYE_Z + 3.0), "octopus_eye", Rigid("head")))
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    d = [-(lo[i] + hi[i]) / 2 for i in range(3)]
    parts = [(at(p, x=d[0], y=d[1], z=d[2]), r, b) for p, r, b in parts]
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    length = hi[2] - lo[2]
    expect(0.95 * LENGTH <= length <= 1.05 * LENGTH, f"squid {length:.0f} mm long; the brief says about {LENGTH:.0f}")
    expect(all(abs(lo[i] + hi[i]) < 1.0 for i in range(3)), f"squid bounds {lo}..{hi} are not centred on the origin")
    expect(length > 2 * (hi[1] - lo[1]) and length > 2 * (hi[0] - lo[0]), "the longest side is Z, mantle tip to arms")
    body = bbox_mm(parts[0][0])
    expect(body[0][2] - lo[2] < 0.01, "the mantle tip is the -Z end")
    expect(sum(r == "octopus_eye" for _, r, _ in parts) == 2, "two eyes")
    expect(sum(r == FIN for _, r, _ in parts) == 6, "two fins and two two-part tentacle clubs")
    skel = _skeleton(d)
    expect(skel.bone("mantle").parent is None and skel.bone("head").parent == "mantle", "mantle is the root, head its child")
    expect(skel.bone("fin_l").head[0] > 0 > skel.bone("fin_r").head[0], "the _l fin is on the +X side")
    expect(abs(skel.bone("mantle").head[2] - lo[2]) < 1.0, "the mantle bone starts at the mantle tip")
    return ([Solid(p, r, b, shading="smooth") for p, r, b in parts], skel, [Solid(p, r, shading="smooth") for p, r, _ in parts])


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    bound, skel, static = solids()
    expect_bone_count(skel, SLUG)
    kw = dict(tol_mm=0.4, ang=0.9, smooth_tol_mm=0.8, smooth_ang=0.6)
    rep = export_solids_glb(bound, d / f"{SLUG}.glb", "Squid", skeleton=skel, **kw)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static, **kw)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("Squid")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Smooth-shaded squid, about 0.5 m: torpedo mantle, two triangular tail fins, head with two large "
                   "eyes, eight short arms and two longer clubbed tentacles, pale reddish. "
                   "Skinned: mantle (root) and head bones, a bone per fin, two bones per arm, three per tentacle. No script.",
        "tags": ["squid", "cephalopod", "creature", "organic", "open-water", "rigged"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [240, LENGTH],
        "mount": "centred on the origin, Y up, arms toward +Z",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}
