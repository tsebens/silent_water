"""stingray: a smooth-shaded stingray about 80 cm across the wings (organics; M26.41, concept #1232). No script. Rigged (M26.42).

Skeleton: `spine0`..`spine5` from the nose to the tail root, then `tail0`..`tail4` out to the tail tip (tail0 is the
spine5 child, the tail rising with the loft); `wing_l0`..`wing_l3` and `wing_r0`..`wing_r3` run across each wing from
the body to the tip, each parented to `spine3`. The body loft blends the two chains per vertex: spine weights near the
centre line, wing-chain weights out on the wings, smoothly between (see `RayBody`). The barb follows the tail and
the eyes the head. Rest pose and triangle count are those of the static mesh.

Brief: a flat diamond body with broad wing fins, two eyes on top, a long thin whip tail with a barb, sandy brown on top
and pale underneath. Centred on the origin (bounding box), Y up, front toward +Z. Palette roles only (M28.12), smooth
skin, one set per asset: `stingray_back` (`kelp_gold`, the sandy brown upper side), `stingray_belly` (`creature_bone`, the pale
underside), `stingray_barb` and `stingray_eye`.

The body and tail are one ruled loft of lens-shaped rings (a domed top, a flatter underside) sampled every ~40 mm from
a Catmull-Rom curve through SECTIONS, nose to tail tip; the wings are the rings' width, the tail the rings that shrink to
a thread and rise toward the tip. Each ring is cut along its own centre line into a top loft and an underside loft, so
the two colours meet in a clean edge round the wing rim.
"""
import math

import build123d as bd

import numpy as np

from cadkit.solids import Solid, at, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Rigid, Skeleton, chain_weights, lay_chain, limit_influences
from cadkit.skin_checks import check_skinned_glb, expect_bone_count

SLUG, GROUP = "stingray", "organics"
USES: list[str] = []
SPAN = 800.0
MAX_TRIANGLES = 8000
# (z, top height, underside depth, half width, as built before centring), nose to tail tip, in mm
SECTIONS = [(300.0, 3.0, 2.0, 3.0), (275.0, 14.0, 6.0, 55.0), (210.0, 28.0, 10.0, 140.0), (110.0, 40.0, 14.0, 255.0),
            (10.0, 46.0, 16.0, 350.0), (-60.0, 44.0, 15.0, 400.0), (-130.0, 34.0, 12.0, 320.0),
            (-200.0, 22.0, 9.0, 170.0), (-260.0, 14.0, 7.0, 45.0), (-320.0, 11.0, 9.0, 20.0),
            (-420.0, 9.0, 9.0, 12.0), (-600.0, 6.5, 6.5, 7.5), (-800.0, 4.5, 4.5, 5.0), (-950.0, 3.0, 3.0, 3.0)]
RISE_FROM, RISE = -320.0, 130.0        # the tail lifts by RISE mm by the tip, on a smooth curve from RISE_FROM
RING = 24                               # points per ring (half of them on each side)
STEP = 40.0
DOME = 0.75                             # < 1 fills out the cross-section
BARB_PTS = [(-390.0, 0.0), (-405.0, 34.0), (-470.0, 0.0)]          # (z, height above the tail), a thin triangle
BARB_T = 3.0
EYE_X, EYE_R = 62.0, 13.0
SPINE_BONES, TAIL_BONES, WING_BONES = 6, 5, 4
WING_ROOT_X, WING_TIP_X, WING_Z = 80.0, 410.0, -40.0   # the wing chain runs along X at WING_Z (before centring)
WING_BLEND_X = 180.0                                    # |x| from which a vertex follows the wing chain alone
MAX_BIND_MM = 280.0


class RayBody:
    """Binding for the body loft: spine chain near the centre line, wing chain on the wings, smoothstep between."""


class RaySkeleton(Skeleton):
    def weights(self, binding, pos_mm):
        if not isinstance(binding, RayBody):
            return super().weights(binding, pos_mm)
        n = len(pos_mm)
        full = np.zeros((n, len(self.bones)))
        spine = [f"spine{i}" for i in range(SPINE_BONES)] + [f"tail{i}" for i in range(TAIL_BONES)]
        cols = [self.index(b) for b in spine]
        full[:, cols] = chain_weights(np.array([self.bone(b).head for b in spine]), self.bone(spine[-1]).tail, pos_mm)
        x = np.asarray(pos_mm)[:, 0]
        x0, x1 = (abs(self.bone(f"wing_l{i}").head[0]) for i in (0, 1))
        t = np.clip((np.abs(x) - x0) / (x1 - x0), 0.0, 1.0)
        f = t * t * (3 - 2 * t)
        full *= (1 - f)[:, None]
        for tag, side in (("l", x >= 0), ("r", x < 0)):
            wing = [f"wing_{tag}{i}" for i in range(WING_BONES)]
            w = chain_weights(np.array([self.bone(b).head for b in wing]), self.bone(wing[-1]).tail, pos_mm)
            full[:, [self.index(b) for b in wing]] += np.where(side, f, 0.0)[:, None] * w
        return limit_influences(full)


def _cr(p0: float, p1: float, p2: float, p3: float, t: float) -> float:
    return 0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3)


def _section(z: float) -> tuple[float, float, float]:
    """Top height, underside depth and half width at z, on a Catmull-Rom curve through SECTIONS."""
    s = SECTIONS
    for i in range(len(s) - 1):
        if s[i + 1][0] <= z <= s[i][0]:
            a, b = s[max(i - 1, 0)], s[min(i + 2, len(s) - 1)]
            t = (s[i][0] - z) / (s[i][0] - s[i + 1][0])
            return tuple(max(_cr(a[k], s[i][k], s[i + 1][k], b[k], t), 1.0) for k in (1, 2, 3))
    raise ValueError(f"z {z} is outside the body")


def _lift(z: float) -> float:
    """The height of the centre line: flat over the body, rising along the tail."""
    if z >= RISE_FROM:
        return 0.0
    u = (RISE_FROM - z) / (RISE_FROM - SECTIONS[-1][0])
    return RISE * u * u


def _zs() -> list[float]:
    top, bot = SECTIONS[0][0], SECTIONS[-1][0]
    n = int((top - bot) / STEP)
    return [top + (bot - top) * i / n for i in range(n + 1)]


def _half(z: float, upper: bool) -> bd.Wire:
    """The upper (or lower) half of the ring at z, closed along the centre line."""
    hu, hl, hw = _section(z)
    c = _lift(z)
    h = hu if upper else hl
    n = RING // 2
    pts = []
    for k in range(n + 1):
        t = math.pi * k / n
        y = h * math.sin(t) ** DOME
        pts.append(bd.Vector(hw * math.cos(t), c + (y if upper else -y), z))
    return bd.Wire.make_polygon(pts, close=True)


def _loft(upper: bool) -> bd.Shape:
    return bd.Solid.make_loft([_half(z, upper) for z in _zs()], ruled=True)


def _skeleton(dx: float, dy: float, dz: float) -> Skeleton:
    """The stingray's bones in the final (centred) frame."""
    top, bot = SECTIONS[0][0], SECTIONS[-1][0]
    spine = lay_chain("spine", [(0.0, 0.0, top), (0.0, 0.0, -300.0)], SPINE_BONES)
    tail_pts = [(0.0, _lift(z), z) for z in np.linspace(-300.0, bot, 14)]
    bones = spine + lay_chain("tail", tail_pts, TAIL_BONES, spine[-1].name)
    host = "spine3"
    for tag, side in (("l", 1), ("r", -1)):
        bones += lay_chain(f"wing_{tag}", [(side * WING_ROOT_X, 0.0, WING_Z), (side * WING_TIP_X, 0.0, WING_Z)], WING_BONES, host)
    sh = lambda p: (p[0] + dx, p[1] + dy, p[2] + dz)
    return RaySkeleton([Bone(b.name, sh(b.head), sh(b.tail), b.parent) for b in bones])


def _host(skel: Skeleton, z: float) -> str:
    """The spine or tail bone whose span covers z (final frame)."""
    chain = [b for b in skel.bones if b.name.startswith(("spine", "tail"))]
    return next((b.name for b in chain if b.tail[2] <= z <= b.head[2]), chain[-1].name)


def solids() -> tuple[list[Solid], Skeleton, list[Solid]]:
    parts: list = [(_loft(True), "stingray_back", RayBody()), (_loft(False), "stingray_belly", RayBody())]
    # the barb: a thin triangular plate standing on the tail, near its root
    face = bd.Face(bd.Wire.make_polygon([bd.Vector(0, _lift(z) + 6.0 + y, z) for z, y in BARB_PTS], close=True))
    parts.append((at(bd.extrude(face, amount=BARB_T, dir=(1, 0, 0)), x=-BARB_T / 2), "stingray_barb", None))
    # two eyes on the top, near the front, standing a little proud of the dome
    for side in (1, -1):
        z = 190.0
        hu, _, hw = _section(z)
        top = hu * math.sin(math.acos(EYE_X / hw)) ** DOME     # the dome's height under the eye
        parts.append((at(bd.Sphere(EYE_R), x=side * EYE_X, y=top, z=z), "stingray_eye", None))
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    d = [-(lo[i] + hi[i]) / 2 for i in range(3)]
    parts = [(at(p, x=d[0], y=d[1], z=d[2]), r, b) for p, r, b in parts]
    lo = [min(bbox_mm(p)[0][i] for p, _, _ in parts) for i in range(3)]
    hi = [max(bbox_mm(p)[1][i] for p, _, _ in parts) for i in range(3)]
    skel = _skeleton(*d)
    # the barb and eyes are rigid on the bone under them
    parts = [(p, r, Rigid(_host(skel, (bbox_mm(p)[0][2] + bbox_mm(p)[1][2]) / 2)) if b is None else b) for p, r, b in parts]
    span = hi[0] - lo[0]
    expect(0.9 * SPAN <= span <= 1.1 * SPAN, f"stingray {span:.0f} mm across the wings; the brief says about {SPAN:.0f}")
    expect(all(abs(lo[i] + hi[i]) < 1.0 for i in range(3)), f"stingray bounds {lo}..{hi} are not centred on the origin")
    expect(hi[2] - lo[2] > span, "the tail makes the Z length longer than the wingspan")
    expect(hi[1] - lo[1] < 0.3 * span, "a flat body: its height is well under a third of the span")
    nose = bbox_mm(parts[0][0])
    expect(nose[1][2] - hi[2] > -0.01, "the nose is the +Z end")
    eyes = [p for p, r, _ in parts if r == "stingray_eye"]
    expect(len(eyes) == 2 and all(bbox_mm(e)[0][1] > 0 or bbox_mm(e)[1][1] > d[1] for e in eyes), "two eyes on top")
    expect(skel.bone("tail0").parent == f"spine{SPINE_BONES - 1}", "the tail chain roots on the last spine bone")
    expect(skel.bone("wing_l0").head[0] > 0 > skel.bone("wing_r0").head[0], "wing_l is on the +X side")
    expect(abs(skel.bone("tail3").tail[2] - lo[2]) < 160.0, "the tail chain runs out to the tail tip")
    return ([Solid(p, r, b, shading="smooth") for p, r, b in parts], skel, [Solid(p, r, shading="smooth") for p, r, _ in parts])


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    bound, skel, static = solids()
    expect_bone_count(skel, SLUG)
    rep = export_solids_glb(bound, d / f"{SLUG}.glb", "Stingray", skeleton=skel, smooth_tol_mm=0.4, smooth_ang=0.4)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static, smooth_tol_mm=0.4, smooth_ang=0.4)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("Stingray")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Smooth-shaded stingray, about 80 cm across the wings: flat diamond body with broad wing fins, two "
                   "eyes on top, a long thin whip tail with a barb, sandy brown above and pale below. Skinned to a 6-bone spine, a 5-bone tail "
                   "and a 4-bone chain across each wing. No script.",
        "tags": ["stingray", "ray", "fish", "creature", "organic", "reef", "sand", "rigged"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [SPAN, 1250.0],
        "mount": "centred on the origin, Y up, front toward +Z",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}
