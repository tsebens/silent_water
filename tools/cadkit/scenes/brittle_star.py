"""Brittle star (organics): about 20 cm across, a small flat disc and five long thin snaky arms with fine edge spines, rigged.

Concept #1249: assets/models/organics/brittle_star/concept/. Arms banded grey and tan, lying on the floor with their
undersides on Y=0, arm 0 toward +Z. Rigged: `root` (the disc) and an 8-bone chain per arm, `arm<i>_<j>` (like the sea
star), parented to the root. Each arm follows a gentle sine curve in the floor plane, a different phase per arm.

Arms are lofted 8-sided flattened tubes (open shells of triangles, nothing boolean-unioned), smooth-shaded; the spines
are small tetrahedra at the two edges of every other station. Roles: octopus_skin (grey bands and disc), creature_bone
(tan bands and spines); no new swatches. Frame (organics, asset_process.md section 1): Y up, floor at Y=0.
"""
import json
import math

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, bbox_mm, export_solids_glb, surfaces
from cadkit.library import out_dir, res, write_entry, note
from cadkit.tscn import Scene
from cadkit.skeleton import Bone, Chain, Rigid, Skeleton, lay_chain
from cadkit.skin_checks import check_skinned_glb, expect_bone_count

SLUG, GROUP = "brittle_star", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
ARMS, ARM_BONES = 5, 8
MAX_BIND_MM = 60.0
GREY, TAN = "brittle_star_dark", "brittle_star_light"
R_START, R_TIP = 12.0, 104.0          # arm radial range (mm); the disc covers the root
STATIONS = 44
SIDES = 8
BAND = 5                             # stations per colour band
AMP, WAVES = 15.0, 1.3              # lateral swing (mm) at the tip, and sine periods along the arm
HALF_W = (5.0, 1.0)                  # arm half-width at the root and at the tip
HEIGHT_FRAC = 0.55                   # arm half-height as a fraction of its half-width
DISC_R, DISC_SIDES = 21.0, 20
DISC = [(21.0, 2.5), (18.5, 5.5), (10.0, 6.8)]
APEX_Y = 7.4
SPINE_LEN, SPINE_FWD, SPINE_HALF = 2.0, 1.4, 0.4
SPAN_MM = 200.0


def centre(k: int, s: float) -> np.ndarray:
    """Centreline point (x, y, z) of arm k at s in 0..1, at the arm's mid-height."""
    a = math.radians(72.0 * k)
    d = np.array([math.sin(a), 0.0, math.cos(a)])
    l = np.array([math.cos(a), 0.0, -math.sin(a)])
    r = R_START + (R_TIP - R_START) * s
    lat = AMP * s * math.sin(2.0 * math.pi * WAVES * s + 1.7 * k)
    h = half_height(s)
    return r * d + lat * l + np.array([0.0, h, 0.0])


def half_width(s: float) -> float:
    return HALF_W[0] + (HALF_W[1] - HALF_W[0]) * s ** 0.8


def half_height(s: float) -> float:
    return HEIGHT_FRAC * half_width(s)


def frame(k: int, s: float) -> tuple[np.ndarray, np.ndarray]:
    """(forward, side) unit vectors in the floor plane at arm k, s."""
    e = 1e-3
    t = centre(k, min(s + e, 1.0)) - centre(k, max(s - e, 0.0))
    t[1] = 0.0
    t /= np.linalg.norm(t)
    return t, np.array([t[2], 0.0, -t[0]])


def ring(k: int, s: float) -> list[np.ndarray]:
    c, (_, side), w, h = centre(k, s), frame(k, s), half_width(s), half_height(s)
    return [c + w * math.cos(th) * side + np.array([0.0, h * math.sin(th), 0.0])
            for th in (2 * math.pi * j / SIDES for j in range(SIDES))]


def face(a, b, c, inside) -> bd.Face:
    a, b, c = (np.asarray(p, float) for p in (a, b, c))
    n = np.cross(b - a, c - a)
    if np.dot(n, (a + b + c) / 3.0 - np.asarray(inside, float)) < 0:
        b, c = c, b
    return bd.Face(bd.Wire.make_polygon([bd.Vector(*a), bd.Vector(*b), bd.Vector(*c)], close=True))


def arm_parts(k: int) -> list[tuple[list[bd.Face], str]]:
    """Faces of arm k per role: a band every BAND stations alternating grey and tan, the tip fanned shut, the spines."""
    ss = [i / (STATIONS - 1) for i in range(STATIONS)]
    rings = [ring(k, s) for s in ss]
    faces: dict[str, list[bd.Face]] = {GREY: [], TAN: []}
    for i in range(STATIONS - 1):
        role = GREY if (i // BAND) % 2 == 0 else TAN
        inside = (centre(k, ss[i]) + centre(k, ss[i + 1])) / 2
        for j in range(SIDES):
            n = (j + 1) % SIDES
            a, b, c, d = rings[i][j], rings[i][n], rings[i + 1][n], rings[i + 1][j]
            faces[role] += [face(a, b, c, inside), face(a, c, d, inside)]
    last = GREY if ((STATIONS - 2) // BAND) % 2 == 0 else TAN
    tip_c = centre(k, 1.0)
    for j in range(SIDES):
        faces[last].append(face(rings[-1][j], rings[-1][(j + 1) % SIDES], tip_c, tip_c - frame(k, 1.0)[0]))
    for i in range(6, STATIONS - 1, 2):
        s = ss[i]
        fwd, side = frame(k, s)
        for sign, j in ((1.0, 0), (-1.0, SIDES // 2)):
            e0, e1 = rings[i][j], rings[i + 1][j]
            up = np.array([0.0, min(SPINE_HALF, 0.8 * half_height(s)), 0.0])
            tip = e0 + sign * side * SPINE_LEN + fwd * SPINE_FWD
            p0, p1 = e0 + up, e0 - up
            inside = (p0 + p1 + e1 + tip) / 4
            faces[TAN] += [face(p0, p1, e1, inside), face(p0, p1, tip, inside), face(p1, e1, tip, inside), face(e1, p0, tip, inside)]
    return [(f, r) for r, f in faces.items() if f]


def disc_parts() -> list[tuple[list[bd.Face], str]]:
    def ringpts(radius: float, y: float) -> list[np.ndarray]:
        return [np.array([radius * math.sin(2 * math.pi * i / DISC_SIDES), y, radius * math.cos(2 * math.pi * i / DISC_SIDES)])
                for i in range(DISC_SIDES)]
    inside = np.array([0.0, 3.0, 0.0])
    rings = [ringpts(r, y) for r, y in DISC]
    out: list[bd.Face] = []
    for s in range(len(rings) - 1):
        for i in range(DISC_SIDES):
            n = (i + 1) % DISC_SIDES
            a, b, c, d = rings[s][i], rings[s][n], rings[s + 1][n], rings[s + 1][i]
            out += [face(a, b, c, inside), face(a, c, d, inside)]
    apex = np.array([0.0, APEX_Y, 0.0])
    floor = np.array([0.0, 0.0, 0.0])
    for i in range(DISC_SIDES):
        n = (i + 1) % DISC_SIDES
        out.append(face(rings[-1][i], rings[-1][n], apex, inside))
        out.append(face(rings[0][i], rings[0][n], floor, inside))
    return [(out, GREY)]


def arm_names(k: int) -> list[str]:
    return [f"arm{k}_{j}" for j in range(ARM_BONES)]


def skeleton() -> Skeleton:
    bones = [Bone("root", (0.0, 2.0, 0.0), (0.0, APEX_Y, 0.0))]
    s0 = 0.0
    for k in range(ARMS):
        line = [centre(k, s0 + (1.0 - s0) * i / 60.0) for i in range(61)]
        bones += lay_chain(f"arm{k}_", line, ARM_BONES, "root")
    return Skeleton(bones)


def _parts() -> list[tuple[list[bd.Face], str, object]]:
    out = [(f, r, Rigid("root")) for f, r in disc_parts()]
    for k in range(ARMS):
        out += [(f, r, Chain(arm_names(k))) for f, r in arm_parts(k)]
    return out


def solids() -> tuple[list[Solid], Skeleton, list[Solid]]:
    parts = _parts()
    allf = [f for faces, _, _ in parts for f in faces]
    lo, hi = bbox_mm(bd.Compound(allf))
    span = max(hi[0] - lo[0], hi[2] - lo[2])
    expect(abs(lo[1]) < 0.01, f"rests on Y=0, lowest point {lo[1]:.2f} mm")
    expect(abs(span - SPAN_MM) < 15.0, f"about 20 cm across: {span:.0f} mm")
    expect(hi[1] < 0.06 * SPAN_MM, f"flat: {hi[1]:.1f} mm tall")
    expect(abs(hi[0] + lo[0]) < 15.0 and abs((hi[2] + lo[2]) / 2) < 15.0, "roughly centred on X/Z")
    expect(hi[2] > 0.8 * R_TIP, f"arm 0 lies toward +Z: {hi[2]:.0f} mm")
    skel = skeleton()
    expect(skel.names()[0] == "root" and len(skel.bones) == 1 + ARMS * ARM_BONES, f"bones: {skel.names()}")
    expect(all(skel.bone(n).parent == ("root" if j == 0 else f"arm{k}_{j - 1}") for k in range(ARMS)
               for j, n in enumerate(arm_names(k))), "each arm chain hangs from the root")
    return ([Solid(bd.Compound(f), r, b, shading="smooth") for f, r, b in parts], skel,
            [Solid(bd.Compound(f), r, shading="smooth") for f, r, _ in parts])


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    bound, skel, static = solids()
    expect_bone_count(skel, SLUG)
    rep = export_solids_glb(bound, d / f"{SLUG}.glb", "BrittleStar", skeleton=skel)
    tris = rep["triangles"]
    static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND_MM, static_mm=static_pos)
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("BrittleStar")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    b = rep["bbox_m"]
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Brittle star: about 20 cm across, a small flat disc and five long thin snaky arms with fine edge spines, "
                   "banded grey and tan. Lies on the floor, one arm toward +Z. Rigged: a root bone and an 8-bone chain per arm "
                   "(arm<i>_<j>). No script.",
        "tags": ["brittle star", "serpent star", "organic", "creature", "seabed", "rigged"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round((b[1][0] - b[0][0]) * 1000), round((b[1][2] - b[0][2]) * 1000)],
        "stand_out_mm": round(b[1][1] * 1000),
        "mount": "lies on the floor at Y=0, one arm toward +Z",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    cams = [
        {"name": "concept_primary", "pos": [0.0, 0.14, 0.27], "look_at": [0.0, 0.0, 0.01], "fov": 40.0},
        {"name": "concept_top", "pos": [0.0, 0.5, 0.0001], "look_at": [0.0, 0.0, 0.0], "ortho": 0.24},
        {"name": "concept_side", "pos": [0.5, 0.01, 0.0], "look_at": [0.0, 0.005, 0.0], "ortho": 0.24},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
