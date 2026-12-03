"""Sea fan (organics): an 80 cm flat lacy fan of fine branching mesh on a short stem.

Concept #1241: assets/models/organics/sea_fan/concept/. Rigged (rig arc #1483): no script or behaviour. Frame (organics,
asset_process.md section 1): Y up, base on Y=0, centred on X, the fan in the XY plane facing +Z.

A seeded recursion grows branches in the plane from the top of a short stout stem: each forks into two (now and then
three), the children splaying a little and being pulled back toward the radial direction so the fan keeps a rounded
outline. Neighbouring twigs of the same generation are then joined by short cross-links, which gives the lace. Every
branch is a thin four-sided tube (wide in the plane, shallow in Z) tapering to a point at the leaves. The fan is
sea_fan_body (coral_tan), the stem sea_fan_stem (organic_umber). Smooth-shaded open shells of triangles.

Rig: a `root` bone up the stem and, per primary branch k (five), a chain `s<k>_0`..`s<k>_3` laid up its main line (at each fork
the child with the most descendants) and hung from the root: 21 bones. The stem follows `root`; every twig and cross-link of
primary k is skinned along k's chain, so the fine lace shares the chains. The mesh at rest is the static fan's.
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

SLUG, GROUP = "sea_fan", "organics"
USES: list[str] = []
MAX_TRIANGLES = 8000
HEIGHT_MM = 800.0               # top of the fan
WIDTH_MM = 760.0
STEM_MM = 110.0                 # the bare stem below the lace
SEED = 3
MAX_GEN = 6
FAN, STEM = "sea_fan_body", "sea_fan_stem"
PRIMARIES = 5
CHAIN_BONES = 4
MAX_BIND = 0.9                  # far-binding limit, fraction of the height: side twigs hang off the main line of a wide fan


def unit(v: np.ndarray) -> np.ndarray:
    return v / np.linalg.norm(v)


def grow() -> tuple[list[dict], list[dict]]:
    """Nodes (pos, gen, parent) and segments (a, b, r0, r1, leaf) in the XY plane, unscaled."""
    rng = np.random.default_rng(SEED)
    origin = np.array([0.0, STEM_MM])
    nodes: list[dict] = [{"p": origin, "gen": 0, "parent": -1}]
    segs: list[dict] = []

    def branch(ni: int, ang: float, length: float, r: float, gen: int) -> None:
        p0 = nodes[ni]["p"]
        d = np.array([math.sin(ang), math.cos(ang)])
        p1 = p0 + d * length * rng.uniform(0.85, 1.15)
        nodes.append({"p": p1, "gen": gen, "parent": ni})
        nj = len(nodes) - 1
        leaf = gen >= MAX_GEN
        segs.append({"a": ni, "b": nj, "r0": r, "r1": r * (0.15 if leaf else 0.8), "leaf": leaf})
        if leaf:
            return
        radial = math.atan2(p1[0] - origin[0], p1[1] - origin[1])
        n = 3 if (gen < 5 and rng.random() < 0.3) else 2
        for i in range(n):
            spread = (i - (n - 1) / 2.0) * rng.uniform(0.3, 0.42)
            a = 0.55 * (ang + spread) + 0.45 * (radial + spread * 0.5)
            a = max(-1.25, min(1.25, a))
            branch(nj, a, length * rng.uniform(0.82, 0.92), r * 0.84, gen + 1)

    for i in range(5):
        branch(0, -0.9 + 1.8 * i / 4.0 + rng.uniform(-0.08, 0.08), 125.0, 11.0, 1)
    return nodes, segs


def cross_links(nodes: list[dict], segs: list[dict]) -> None:
    """Join neighbours of the same generation that are close, the lace between the branches."""
    rng = np.random.default_rng(SEED + 1)
    parents = {n["parent"] for n in nodes}
    for gen in range(3, MAX_GEN + 1):
        ids = [i for i, n in enumerate(nodes) if n["gen"] == gen]
        ids.sort(key=lambda i: math.atan2(nodes[i]["p"][0], nodes[i]["p"][1] - STEM_MM))
        for a, b in zip(ids, ids[1:]):
            if nodes[a]["parent"] == nodes[b]["parent"]:
                continue
            dist = float(np.linalg.norm(nodes[a]["p"] - nodes[b]["p"]))
            if dist < 120.0 * 0.87 ** gen * 2.2 and rng.random() < 0.6:
                segs.append({"a": a, "b": b, "r0": 3.0, "r1": 3.0, "leaf": False, "link": True})


def scale_to_height(nodes: list[dict], segs: list[dict]) -> float:
    ys = np.array([n["p"][1] for n in nodes])
    xs = np.array([n["p"][0] for n in nodes])
    s = (HEIGHT_MM - STEM_MM) / (ys.max() - STEM_MM)
    sx = min(s, WIDTH_MM / (xs.max() - xs.min()))           # keep the fan about as wide as the concept
    for n in nodes:
        n["p"] = np.array([(n["p"][0] - (xs.max() + xs.min()) / 2) * sx, STEM_MM + (n["p"][1] - STEM_MM) * s])
    for sg in segs:
        sg["r0"] *= s
        sg["r1"] *= s
    return s


def tube(pa, pb, r0, r1, depth_k, sides_in_plane: bool, leaf: bool) -> list[tuple]:
    """A four-sided tube from pa to pb (XY plane points): wide in the plane, depth_k of that in Z; apex at the end if leaf."""
    a3 = np.array([pa[0], pa[1], 0.0])
    b3 = np.array([pb[0], pb[1], 0.0])
    d = unit(b3 - a3)
    n = np.array([-d[1], d[0], 0.0])
    z = np.array([0.0, 0.0, 1.0])

    def ring(c, r):
        return [c + n * r, c + z * r * depth_k, c - n * r, c - z * r * depth_k]

    ra, rb = ring(a3, r0), ring(b3, r1)
    tris = []
    mid = (a3 + b3) / 2

    def add(t, ref):
        q = np.cross(t[1] - t[0], t[2] - t[0])
        tris.append(t if np.dot(q, (t[0] + t[1] + t[2]) / 3.0 - ref) > 0 else (t[0], t[2], t[1]))

    for j in range(4):
        j2 = (j + 1) % 4
        if leaf:
            apex = b3 + d * max(r1, 1.5) * 2.0
            add((ra[j], apex if False else rb[j], rb[j2]), mid)
            add((ra[j], rb[j2], ra[j2]), mid)
            add((rb[j], apex, rb[j2]), b3)
        else:
            add((ra[j], rb[j], rb[j2]), mid)
            add((ra[j], rb[j2], ra[j2]), mid)
    return tris


def stem_tris() -> list[tuple]:
    """A short tapering round stem, with a couple of knobs, from the floor to the fan root."""
    sides, rings = 8, 5
    pts = []
    for k in range(rings):
        s = k / (rings - 1)
        r = 36.0 * (1.0 - 0.45 * s) * (1.15 if k == 0 else 1.0)
        c = np.array([8.0 * math.sin(2.0 * s), STEM_MM * s * 1.02, 0.0])
        pts.append([c + r * np.array([math.cos(2 * math.pi * j / sides), 0.0, math.sin(2 * math.pi * j / sides)])
                    for j in range(sides)])
    tris = []
    for k in range(rings - 1):
        ref = (pts[k][0] + pts[k][sides // 2]) / 2
        for j in range(sides):
            j2 = (j + 1) % sides
            for t in ((pts[k][j], pts[k + 1][j], pts[k + 1][j2]), (pts[k][j], pts[k + 1][j2], pts[k][j2])):
                q = np.cross(t[1] - t[0], t[2] - t[0])
                tris.append(t if np.dot(q, (t[0] + t[1] + t[2]) / 3.0 - ref) > 0 else (t[0], t[2], t[1]))
    return tris


def faces(tris: list[tuple]) -> list[bd.Face]:
    return [bd.Face(bd.Wire.make_polygon([bd.Vector(*p) for p in t], close=True)) for t in tris]


def primary_of(nodes: list[dict], i: int) -> int:
    """Index (0..4) of the primary branch node `i` belongs to, by order of the primaries' first nodes."""
    while nodes[i]["parent"] > 0:
        i = nodes[i]["parent"]
    return [j for j, n in enumerate(nodes) if n["parent"] == 0 and j > 0].index(i)


def main_line(nodes: list[dict], k: int) -> list[tuple[float, float, float]]:
    """The stem top, then the nodes of primary k's main line (at each fork the child with most descendants)."""
    kids: dict[int, list[int]] = {}
    for i, n in enumerate(nodes):
        kids.setdefault(n["parent"], []).append(i)

    def size(i: int) -> int:
        return 1 + sum(size(c) for c in kids.get(i, []))

    line = [0, [j for j, n in enumerate(nodes) if n["parent"] == 0 and j > 0][k]]
    while kids.get(line[-1]):
        line.append(max(kids[line[-1]], key=size))
    return [(float(nodes[i]["p"][0]), float(nodes[i]["p"][1]), 0.0) for i in line]


def bone_names(k: int) -> list[str]:
    return [f"s{k}_{i}" for i in range(CHAIN_BONES)]


def solids() -> tuple[list[Solid], list[Solid], Skeleton]:
    """The fan bound to its skeleton, and the same parts unbound."""
    nodes, segs = grow()
    cross_links(nodes, segs)
    scale_to_height(nodes, segs)
    assert sum(1 for n in nodes[1:] if n["parent"] == 0) == PRIMARIES
    ox, oy = float(nodes[0]["p"][0]), float(nodes[0]["p"][1])
    bones = [Bone("root", (ox, 6.0, 0.0), (ox, oy, 0.0))]
    for k in range(PRIMARIES):
        bones += lay_chain(f"s{k}_", main_line(nodes, k), CHAIN_BONES, "root")
    skel = Skeleton(bones)
    fan: list[list[tuple]] = [[] for _ in range(PRIMARIES)]
    for sg in segs:
        fan[primary_of(nodes, sg["b"])] += tube(nodes[sg["a"]]["p"], nodes[sg["b"]]["p"], max(sg["r0"], 2.2),
                                                max(sg["r1"], 2.2), 0.8, True, sg["leaf"])
    bound = [Solid(bd.Compound(faces(t)), FAN, Chain(bone_names(k)), shading="smooth") for k, t in enumerate(fan)]
    static = [Solid(bd.Compound(faces(t)), FAN, shading="smooth") for t in fan]
    bound.append(Solid(bd.Compound(faces(stem_tris())), STEM, Rigid("root"), shading="smooth"))
    static.append(Solid(bd.Compound(faces(stem_tris())), STEM, shading="smooth"))
    return bound, static, skel


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    parts, static, skel = solids()
    expect_bone_count(skel, SLUG)
    expect(len(skel.bones) == 1 + PRIMARIES * CHAIN_BONES, f"{len(skel.bones)} bones is not a root plus {CHAIN_BONES} per primary")
    lo, hi = bbox_mm(bd.Compound([s.shape for s in parts]))
    expect(abs(lo[1]) < 0.5, f"base on Y=0, lowest point {lo[1]:.2f} mm")
    expect(abs(hi[1] - HEIGHT_MM) < 60.0, f"about 80 cm tall: {hi[1]:.0f} mm")
    expect(abs((hi[0] + lo[0]) / 2) < 80.0, "centred on X")
    expect(abs((hi[2] + lo[2]) / 2) < 15.0, "centred on Z")
    expect(hi[2] - lo[2] < 90.0, f"flat, standing in one plane: {hi[2] - lo[2]:.0f} mm deep")
    expect(500.0 < hi[0] - lo[0] < 1000.0, f"a fan 0.5 to 1 m wide: {hi[0] - lo[0]:.0f} mm")
    rep = export_solids_glb(parts, d / f"{SLUG}.glb", "SeaFan", skeleton=skel)
    static_pos = np.concatenate([sf[1] for sf in surfaces(static)]) * 1000.0
    check_skinned_glb(d / f"{SLUG}.glb", SLUG, max_bind_mm=MAX_BIND * HEIGHT_MM, static_mm=static_pos)
    tris = rep["triangles"]
    expect(tris <= MAX_TRIANGLES, f"{tris} triangles; the organics budget is {MAX_TRIANGLES}")
    s = Scene("SeaFan")
    s.node("Body", instance=rep["glb"])
    s.write(d / f"{SLUG}.tscn")
    _cameras(d)
    write_entry(GROUP, SLUG, {
        "kind": "organic",
        "summary": "Sea fan: a rigged 80 cm flat lacy fan of fine branching red-orange mesh in the XY plane "
                   "(facing +Z) on a short stem, smooth-shaded: a root bone and a 4-bone chain per primary branch. "
                   "Sits on the floor at Y=0, centred on X. No script.",
        "tags": ["sea fan", "gorgonian", "coral", "reef", "organic", "seabed", "rigged", "branching"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [round(hi[0] - lo[0]), round(hi[2] - lo[2])],
        "stand_out_mm": round(hi[1]),
        "mount": "sits on the floor at Y=0, centred on X, fan facing +Z",
        "triangles": tris,
    }, bones=skel.names())
    return {"slug": SLUG, "triangles": tris}


def _cameras(d) -> None:
    """Review cameras: the concept's two views (front, side) and a three-quarter."""
    cams = [
        {"name": "concept_primary", "pos": [0.0, 0.45, 2.0], "look_at": [0.0, 0.42, 0.0], "ortho": 1.0},
        {"name": "concept_side", "pos": [2.0, 0.42, 0.0], "look_at": [0.0, 0.42, 0.0], "ortho": 1.0},
        {"name": "three_quarter", "pos": [1.3, 0.7, 1.6], "look_at": [0.0, 0.4, 0.0], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
