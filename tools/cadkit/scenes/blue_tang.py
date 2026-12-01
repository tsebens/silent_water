"""blue_tang: a smooth-shaded blue tang (organics), rigged (M26.22, concept #1223). No script.

Skeleton: spine0..spine4 from the head (just behind the eye) to the tail root, then `tail` (the fin) as the last spine
child, named as the herring's and clownfish's so `SwimTuning` fits; `dorsal`, `anal` and `pectoral_l/r` are rigid fins
parented to the spine bone they root on. The body, marking and blue ovals are weighted along the spine, the tail fin along
spine4 and `tail`; the head, eyes, mouth and fins are rigid. The look and triangle count at rest are those of the static fish.

Brief: about 25 cm nose to tail, centred on the origin, Y up, nose toward +Z. A flat oval blue body, a black
marking along the back that sweeps down to the tail root around a blue oval, a bright yellow lunate tail, small
pectoral, dorsal and anal fins and a small mouth. Palette roles only: `blue_tang_*` roles on the angelfish swatches (no new swatch)
and `trim_black`.

The marking is a thin partial loft of the body's own sections, pushed out a little, so it follows the flank.
"""
import math

import build123d as bd

import numpy as np

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count

SLUG, GROUP = "blue_tang", "organics"
USES: list[str] = []
LENGTH = 250.0
MAX_TRIANGLES = 8000
SPINE_BONES = 5
HEAD_Z, TAIL_ROOT_Z, TAIL_END_Z = 100.0, -75.0, -125.0   # spine runs head to tail root (pre-centring z); the tail bone to the fin's end
MAX_BIND_MM = 130.0
# (z, half height, half width), nose to tail root (mm, before centring)
SECTIONS = [(125.0, 2.0, 2.0), (120.0, 12.0, 5.0), (108.0, 27.0, 9.0), (90.0, 40.0, 12.0), (60.0, 47.0, 13.5),
            (25.0, 48.0, 13.5), (-10.0, 43.0, 12.0), (-40.0, 30.0, 9.0), (-60.0, 15.0, 6.0), (-75.0, 8.0, 4.0)]
RING = 20
MARK_PTS = 12                                     # points across the marking's arc
MARK_PUSH = 0.7
MARK_MAX_SPAN = 180.0                             # degrees the marking's widest arc spans (at the tail root)
FIN_T = 1.4
TAIL_PTS = [(6, -70), (14, -88), (28, -108), (40, -125), (27, -121), (14, -116), (0, -113),
            (-14, -116), (-27, -121), (-40, -125), (-28, -108), (-14, -88), (-6, -70)]       # (y, z)
PECT_PTS = [(-2, 62), (-5, 50), (-16, 42), (-24, 46), (-18, 56), (-10, 62)]
DORSAL_ROOT = (45.0, 48.0)       # (y, z) of the dorsal fin's root inside the body (pre-centring)
ANAL_ROOT = (-45.0, 20.0)
PECT_BIAS = 24.0     # degrees the pectorals rest swung out from the flank; the swim's stroke (blue_tang_swim_tuning.tres) is ±2° at cruise and at most about ±7°
PECT_REST_TOL_MM = 8.5   # how far a pectoral's tip may rest from where the earlier build had it (3.4% of the length)
PECT_EDGE_PTS = [(-14, 42.5), (-24, 46), (-21, 50), (-15, 46)]


def _lerp_section(z: float) -> tuple[float, float]:
    for (z0, h0, w0), (z1, h1, w1) in zip(SECTIONS, SECTIONS[1:]):
        if z1 <= z <= z0:
            t = (z0 - z) / (z0 - z1)
            return h0 + (h1 - h0) * t, w0 + (w1 - w0) * t
    raise ValueError(f"z {z} is outside the body")


def _ring(z: float, hh: float, hw: float) -> bd.Wire:
    pts = [bd.Vector(hw * math.cos(2 * math.pi * k / RING), hh * math.sin(2 * math.pi * k / RING), z) for k in range(RING)]
    return bd.Wire.make_polygon(pts, close=True)


def _on_ring(z: float, deg: float, push: float) -> bd.Vector:
    """The point at `deg` (the ring's own parameter) on the body's ring polygon at z, `push` mm out along its edge's normal.
    Offset from the polygon the body is built from, not from the ellipse, so a marking point clears the body by `push`
    wherever it falls between two ring vertices."""
    hh, hw = _lerp_section(z)
    step = 360.0 / RING
    k = min(int(deg // step), RING - 1)
    f = (deg - k * step) / step

    def v(i: int) -> tuple[float, float]:
        a = 2 * math.pi * (i % RING) / RING
        return hw * math.cos(a), hh * math.sin(a)

    (x0, y0), (x1, y1) = v(k), v(k + 1)
    ex, ey = x1 - x0, y1 - y0
    n = math.hypot(ex, ey)
    return bd.Vector(x0 + ex * f + push * ey / n, y0 + ey * f - push * ex / n, z)


def _mark_arc(z: float) -> tuple[float, float]:
    """Degrees (from +X, upward) the marking spans at z: the back forward, widening to the whole peduncle at the tail."""
    t = min(1.0, max(0.0, (35.0 - z) / 105.0))
    return 22.0 - 22.0 * t * t, 135.0 + 45.0 * t * t


MARK_ZS = sorted({z for z in [74.0 - 4.0 * i for i in range(38)] + [-75.0]}, reverse=True)   # the marking's rings
# The body is lofted through its own sections and also through every ring of the marking, so the two share their z
# stations: skinned by position along the spine, a marking vertex then gets exactly the weights of the body vertex it
# sits over, and the marking follows the flank through a bend instead of cutting across its chords.
BODY_ZS = sorted({s[0] for s in SECTIONS} | set(MARK_ZS), reverse=True)


def _marking() -> bd.Shape:
    zs = MARK_ZS
    wires = []
    for z in zs:
        hh, hw = _lerp_section(z)
        a0, a1 = _mark_arc(z)
        pts = []
        for i in range(MARK_PTS):
            pts.append(_on_ring(z, a0 + (a1 - a0) * i / (MARK_PTS - 1), MARK_PUSH))
        wires.append(bd.Wire.make_polygon(pts, close=True))
    return bd.Solid.make_loft(wires, ruled=True)


def _plate(pts: list[tuple[float, float]], thick: float = FIN_T) -> bd.Shape:
    """A plate in the YZ plane from (y, z) points, `thick` about X=0."""
    face = bd.Face(bd.Wire.make_polygon([bd.Vector(0, y, z) for y, z in pts], close=True))
    return at(bd.extrude(face, amount=thick, dir=(1, 0, 0)), x=-thick / 2)


def _median_fin(z0: float, z1: float, rise: float, sign: int) -> bd.Shape:
    """A dorsal (sign 1) or anal (-1) fin whose base sits just inside the body from z0 to z1 (z0 > z1)."""
    zs = [z0 + (z1 - z0) * i / 8 for i in range(9)]
    base = [(sign * (_lerp_section(z)[0] - 3.0), z) for z in zs]
    top = []
    for i, z in enumerate(zs):
        t = i / 8
        h = rise * (0.55 + 0.45 * math.sin(math.pi * min(1.0, t * 1.1)))
        top.append((sign * (_lerp_section(z)[0] + h), z))
    return _plate(base + top[::-1])


def _paired(pts: list[tuple[float, float]], root_x: float, lean: float, thick: float) -> list[bd.Shape]:
    """A fin on each side, leaning `lean` degrees out at the tip and swung `PECT_BIAS` degrees away from the flank about
    the root (a vertical axis), so the flap, which is symmetric about the bone's rest, mostly goes outward."""
    y0 = pts[0][0]
    z0 = PECT_PTS[0][1]      # the blue fin's root, for both plates, so the yellow edge turns with it
    return [at(at(at(at(_plate(pts, thick), y=-y0), rz=s * lean), z=-z0).moved(bd.Location((0, 0, 0), (0, -s * PECT_BIAS, 0))),
               x=s * root_x, y=y0, z=z0) for s in (1, -1)]


def _skeleton(dx: float, dy: float, dz: float) -> Skeleton:
    """The blue tang's bones in the final (centred) frame."""
    spine = lay_chain("spine", [(0.0, dy, HEAD_Z + dz), (0.0, dy, TAIL_ROOT_Z + dz)], SPINE_BONES)
    bones = spine + [Bone("tail", spine[-1].tail, (0.0, dy, TAIL_END_Z + dz), spine[-1].name)]

    def host(z: float) -> str:
        return next((b.name for b in spine if b.tail[2] <= z <= b.head[2]), spine[0].name if z > 0 else spine[-1].name)

    def fin(name: str, root: tuple, tip: tuple) -> Bone:
        r = (root[0] + dx, root[1] + dy, root[2] + dz)
        return Bone(name, r, (tip[0] + dx, tip[1] + dy, tip[2] + dz), host(r[2]))

    bones.append(fin("dorsal", (0.0, DORSAL_ROOT[0], DORSAL_ROOT[1]), (0.0, DORSAL_ROOT[0] + 18.0, DORSAL_ROOT[1] - 40.0)))
    bones.append(fin("anal", (0.0, ANAL_ROOT[0], ANAL_ROOT[1]), (0.0, ANAL_ROOT[0] - 16.0, ANAL_ROOT[1] - 30.0)))
    tip = min(PECT_PTS, key=lambda q: q[0])
    for side, tag in ((1, "l"), (-1, "r")):
        bones.append(fin(f"pectoral_{tag}", (side * 11.5, *PECT_PTS[0]), (side * 17.5, *tip)))
    return Skeleton(bones)


def solids() -> tuple[list[Solid], Skeleton, list[Solid]]:
    spine = [f"spine{i}" for i in range(SPINE_BONES)]
    along, tail_chain = Chain(spine + ["tail"]), Chain([spine[-1], "tail"])
    parts: list = [(bd.Solid.make_loft([_ring(z, *_lerp_section(z)) for z in BODY_ZS], ruled=True), "blue_tang_body", along),
                   (_marking(), "blue_tang_marking", along)]
    # the blue oval inside the marking, standing a hair proud of it on each flank
    hh, hw = _lerp_section(36.0)
    oy = hh * 0.5
    ox = hw * math.sqrt(1 - (oy / hh) ** 2)
    oval_pts = [bd.Vector(0, 11.0 * math.sin(2 * math.pi * k / 16), 20.0 * math.cos(2 * math.pi * k / 16)) for k in range(16)]
    oval = bd.extrude(bd.Face(bd.Wire.make_polygon(oval_pts, close=True)), amount=3.0, dir=(1, 0, 0))
    for side in (1, -1):
        parts.append((at(oval, x=(ox + MARK_PUSH + 0.3) if side > 0 else -(ox + MARK_PUSH + 0.3) - 3.0, y=oy, z=36.0), "blue_tang_body", along))
    parts += [(_plate(TAIL_PTS, FIN_T + 0.4), "blue_tang_fin_yellow", tail_chain),
              (_median_fin(62.0, -62.0, 10.0, 1), "blue_tang_fin_blue", Rigid("dorsal")),
              (_median_fin(30.0, -58.0, 8.0, -1), "blue_tang_fin_blue", Rigid("anal"))]
    for pair, role in ((_paired(PECT_PTS, 11.5, 12.0, FIN_T), "blue_tang_fin_blue"),
                                    (_paired(PECT_EDGE_PTS, 11.5, 12.0, FIN_T + 0.6), "blue_tang_fin_yellow")):
        parts += [(f, role, Rigid(f"pectoral_{tag}")) for tag, f in zip("lr", pair)]
    for side in (1, -1):
        hh, hw = _lerp_section(100.0)
        parts.append((at(bd.Sphere(3.6), x=side * hw * 0.93, y=hh * 0.28, z=100.0), "trim_black", Rigid("spine0")))
    parts.append((at(bd.Sphere(2.2), y=-3.0, z=121.5), "trim_black", Rigid("spine0")))
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    d = [-(lo[i] + hi[i]) / 2 for i in range(3)]
    parts = [(at(p, x=d[0], y=d[1], z=d[2]), r, b) for p, r, b in parts]
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    length = hi[2] - lo[2]
    expect(240.0 <= length <= 260.0, f"blue tang {length:.0f} mm long; the brief says about 250")
    expect(all(abs(lo[i] + hi[i]) < 1.0 for i in range(3)), f"blue tang bounds {lo}..{hi} are not centred on the origin")
    expect(length > hi[1] - lo[1] and length > hi[0] - lo[0], "the longest side is Z, nose to tail")
    body = bbox_mm(parts[0][0])
    expect(body[1][2] > 0 > body[0][2] and abs(body[1][2] - hi[2]) < 0.01, "the body's nose is the +Z end and the tail is at -Z")
    tail = bbox_mm(parts[4][0])
    expect(tail[0][2] < body[0][2] - 30.0, "the tail stands behind the body, at -Z")
    expect(sum(1 for _, r, _ in parts if r == "blue_tang_fin_yellow") >= 3, "a yellow tail and yellow pectoral edges")
    expect(hi[1] - lo[1] > 0.35 * length, "a deep body: the flat oval is at least a third as tall as it is long")
    skel = _skeleton(*d)
    # the rest look: a fin's tip, 20 mm from its root, moves by 20 mm * sin(bias) from the earlier build
    tip_move = 20.0 * math.sin(math.radians(PECT_BIAS))
    expect(tip_move <= PECT_REST_TOL_MM, f"the pectorals rest swung out {PECT_BIAS} degrees: tips {tip_move:.1f} mm from the earlier rest, "
                                         f"more than the {PECT_REST_TOL_MM} mm allowed")
    expect(MARK_MAX_SPAN / (MARK_PTS - 1) <= 360.0 / RING,
           "the marking is sampled at least as densely as the body's rings, so it follows the flank through a bend")
    expect(set(MARK_ZS) <= set(BODY_ZS), "the body has a ring at every ring of the marking, so they share skin weights")
    expect(skel.names()[:SPINE_BONES] == spine and skel.bone("tail").parent == spine[-1], "the tail bone is the last spine child")
    expect(abs(skel.bone("tail").tail[2] - lo[2]) < 1.0, "the tail bone ends at the tail fin's end")
    expect(skel.bone("dorsal").parent not in ("spine0", "tail"), "the dorsal fin roots on the mid-body spine")
    return ([Solid(p, r, b, shading="smooth") for p, r, b in parts], skel, [Solid(p, r, shading="smooth") for p, r, _ in parts])


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    bound, skel, static = solids()
    expect_bone_count(skel, SLUG)
    rep = export_solids_glb(bound, d / f"{SLUG}.glb", "BlueTang", skeleton=skel, smooth_tol_mm=0.1, smooth_ang=0.4)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static, smooth_tol_mm=0.1, smooth_ang=0.4)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("BlueTang")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Smooth-shaded blue tang, about 25 cm: flat oval blue body, black back marking around a blue "
                   "oval, bright yellow lunate tail, small pectoral, dorsal and anal fins, small mouth. Skinned to a 5-bone spine, "
                   "tail and fin bones. No script.",
        "tags": ["blue tang", "fish", "creature", "organic", "reef", "rigged"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [60, LENGTH],
        "mount": "centred on the origin, Y up, nose toward +Z",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}
