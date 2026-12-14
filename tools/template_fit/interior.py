# /// script
# requires-python = ">=3.11,<3.13"
# dependencies = ["numpy", "trimesh", "manifold3d", "scipy", "libigl", "scikit-image", "fast-simplification", "shapely",
#                 "mapbox-earcut", "rtree"]
# ///
"""Hollow a scripted model's hull and give it a glass dome and bulkheads (#2439, #2440, #2441).

    uv run interior.py <asset_dir>

<asset_dir> is a model godot_export.py wrote, e.g. assets/models/vehicles/scout_template. It must hold:

- `source/<name>_solid.glb`: the model as godot_export.py wrote it, every part a solid lump. This is the input, and it
  is never changed. After a new export, copy the fresh `<name>.glb` there before running this.
- `interior.json`: the wall thickness, the deck levels and the bulkheads (read its `about`).

Writes:

- `<name>.glb`: the solid model with two meshes replaced. `hull__Hull` loses the faces the dome covered (the flat wall
  behind the glass), so the hull is open to the dome. `dome__Glass` becomes a shell: the outer face of the old lump and
  an inner face one wall thickness in.
- `<name>_interior.glb`: `Lining`, the inside face of the hull (one wall thickness in from the outside, facing inward),
  `DomeSeal`, a ring over the joint between the lining and the glass, one `Deck_<level>` per deck, cut to
  the hull's plan under it, the ladder shaft's two round `ShaftWall_<side>` ends, and one `Bulkhead_<name>` slab per bulkhead, cut to the hull's section there, with a capsule opening per hatch.
- `<name>_interior.tscn`: that mesh on the `interior_panel` role, a `capsule_wall_hatch` in every opening, and the
  shaft's `ladder`, from the lowest deck to the roof.
- `<name>.tscn`: the glass moves to the palette's `glass` role, and the interior scene is instanced as `Interior`.

How the hollow is made: the hull and the dome lump are joined into one solid, the distance to that solid's surface is
sampled on a grid, and the cabin is everything deeper than the wall thickness (marching cubes on that distance). The
same grid gives each bulkhead its outline, so a bulkhead always fits the wall it meets. Sub frame: bow -Z, +X
starboard, Y up, metres.
"""
import json
import struct
import sys
from pathlib import Path

import fast_simplification
import igl
import manifold3d as m3
import numpy as np
import shapely
import trimesh
from shapely.geometry import Polygon
from skimage import measure

REPO = Path(__file__).resolve().parents[2]
GLASS_ROLE = "res://assets/palette/roles/glass.tres"
PANEL_ROLE = "res://assets/palette/roles/interior_panel.tres"
HATCH = {"left": "res://assets/models/panels/capsule_wall_hatch/capsule_wall_hatch_left.tscn",
         "right": "res://assets/models/panels/capsule_wall_hatch/capsule_wall_hatch_right.tscn"}
LADDER = "res://assets/models/facility_parts/ladder/ladder.tscn"
LADDER_PITCH = 0.3                  # ladder: rung spacing (m)
LADDER_CLIMB_LINE = 0.5             # how far from its wall the climber is (m)
LADDER_WIDTH = 0.4                  # and its width over the rails (m)
FRAME_NARROW, FRAME_WIDE = 0.38, 0.51 # capsule_wall_hatch: its frame's reach either side of the opening's centre (m)
FRAME_GAP = 0.02                    # and the air left between a frame and the end of the shaft's flat side (m)
SHAFT_ARC = 12                      # segments in a quarter of the shaft's round ends
MIN_PIECE = 0.02                    # a scrap of deck or wall smaller than this is dropped (m2)
HATCH_CLEAR = (0.60, 1.20)          # capsule_wall_hatch: the clear opening (m)
HATCH_COLLAR = (0.89, 1.36)         # its collar's footprint on the bulkhead (m)
HEADROOM = 1.80                     # what --sections sizes a deck for: the player (1.75 m) and a little air (m)
HATCH_SILL = 0.25                   # the opening's lower edge above the deck (m)
PITCH = 0.025                       # grid spacing for the distance field (m)
EMBED = 0.03                        # how far a bulkhead's edge runs into the hull wall (m)
DECK_EMBED = 0.02                   # and a deck's edge, at its walking surface (m)
DOME_GROW = 0.002                   # the dome lump is grown this much before the join, so no paper-thin gap is left
INTRUDER_GAP = 0.03                 # the lining stands this far off a part that reaches in through the hull (m)
LAP = 0.015                         # the lining runs this far under the edge of the glass's inner face (m)
GLASS_CLEAR = 0.004                 # and the inner face stands this far in front of it (m)
SEAL_CLEAR = 0.012                  # the seal ring over that joint stands this far in front of the lining (m)
SEAL_OUT, SEAL_IN = 0.02, 0.05      # and reaches this far outside and inside the joint (m)
INNER_SUBDIVISIONS = 3              # icosphere subdivisions for the glass's inner face
WINDOW_SIDES = 64
STAND_WIDTH = 0.8                   # the narrowest aisle (the programs' aisle_min_m), for the --sections standing-room table (m)
CAPSULE_ARC = 12                    # segments in each end of a capsule opening

COMP = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
CODE = {np.dtype(v): k for k, v in COMP.items()}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


# ---- GLB in and out -------------------------------------------------------------------------------------------------

def read_glb(path: Path) -> tuple[dict, bytearray]:
    data = path.read_bytes(); off = 12; chunks = []
    while off < len(data):
        n, _kind = struct.unpack_from("<I4s", data, off); chunks.append(data[off + 8:off + 8 + n]); off += 8 + n
    return json.loads(chunks[0]), bytearray(chunks[1])


def write_glb(path: Path, doc: dict, blob: bytearray) -> None:
    doc["buffers"] = [{"byteLength": len(blob)}]
    text = json.dumps(doc, separators=(",", ":")).encode(); text += b" " * (-len(text) % 4)
    body = bytes(blob) + b"\0" * (-len(blob) % 4)
    path.write_bytes(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(body)) + struct.pack("<I4s", len(text), b"JSON") + text
                     + struct.pack("<I4s", len(body), b"BIN\0") + body)


def accessor(doc: dict, blob: bytearray, i: int) -> np.ndarray:
    a = doc["accessors"][i]; v = doc["bufferViews"][a["bufferView"]]
    dt = np.dtype(COMP[a["componentType"]]); w = WIDTH[a["type"]]
    if v.get("byteStride", dt.itemsize * w) != dt.itemsize * w:
        raise SystemExit("interleaved buffer views are not handled")
    return np.frombuffer(blob, dt, a["count"] * w, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(a["count"], w).copy()


def add(doc: dict, blob: bytearray, arr: np.ndarray, kind: str, target: int, bounds: bool = False) -> int:
    blob.extend(b"\0" * (-len(blob) % 4))
    doc["bufferViews"].append({"buffer": 0, "byteOffset": len(blob), "byteLength": arr.nbytes, "target": target})
    blob.extend(arr.tobytes())
    a = {"bufferView": len(doc["bufferViews"]) - 1, "componentType": CODE[arr.dtype], "count": len(arr), "type": kind}
    if bounds:
        a["min"], a["max"] = arr.min(0).tolist(), arr.max(0).tolist()
    doc["accessors"].append(a)
    return len(doc["accessors"]) - 1


def primitive(doc: dict, blob: bytearray, m: dict) -> dict:
    """A primitive from {"pos", "nrm", "uv", "faces"}."""
    return {"attributes": {"POSITION": add(doc, blob, m["pos"].astype(np.float32), "VEC3", 34962, True),
                           "NORMAL": add(doc, blob, m["nrm"].astype(np.float32), "VEC3", 34962),
                           "TEXCOORD_0": add(doc, blob, m["uv"].astype(np.float32), "VEC2", 34962)},
            "indices": add(doc, blob, m["faces"].astype(np.uint32).reshape(-1, 1), "SCALAR", 34963), "mode": 4}


def prune(doc: dict, blob: bytearray) -> bytearray:
    """Drop the accessors no mesh uses any more, and their bytes."""
    used = sorted({i for m in doc["meshes"] for p in m["primitives"] for i in [*p["attributes"].values(), p["indices"]]})
    out = bytearray(); views, accs = [], []
    for i in used:
        a = dict(doc["accessors"][i]); v = dict(doc["bufferViews"][a["bufferView"]])
        start = v.get("byteOffset", 0)
        out.extend(b"\0" * (-len(out) % 4)); v["byteOffset"] = len(out); out.extend(blob[start:start + v["byteLength"]])
        a["bufferView"] = len(views); views.append(v); accs.append(a)
    to = {old: new for new, old in enumerate(used)}
    for m in doc["meshes"]:
        for p in m["primitives"]:
            p["attributes"] = {k: to[i] for k, i in p["attributes"].items()}; p["indices"] = to[p["indices"]]
    doc["accessors"], doc["bufferViews"] = accs, views
    return out


def scale_model(doc: dict, blob: bytearray, factor: float) -> None:
    """Scale every mesh in place, about the origin."""
    done: set[int] = set()
    for i in (p["attributes"]["POSITION"] for m in doc["meshes"] for p in m["primitives"]):
        if i in done:
            continue
        done.add(i)
        a = doc["accessors"][i]; start = doc["bufferViews"][a["bufferView"]].get("byteOffset", 0) + a.get("byteOffset", 0)
        pos = (np.frombuffer(blob, np.float32, a["count"] * 3, start) * np.float32(factor)).astype(np.float32)
        blob[start:start + pos.nbytes] = pos.tobytes()
        a["min"], a["max"] = pos.reshape(-1, 3).min(0).tolist(), pos.reshape(-1, 3).max(0).tolist()
    for n in doc["nodes"]:
        if "matrix" in n or "scale" in n:
            raise SystemExit(f"{n.get('name')} carries a matrix or a scale; cannot scale the model")
        if "translation" in n:
            n["translation"] = [x * factor for x in n["translation"]]


def node_mesh(doc: dict, blob: bytearray, name: str) -> tuple[dict, dict]:
    """A node's one primitive (the glTF object) and its arrays."""
    node = next(n for n in doc["nodes"] if n.get("name") == name)
    if any(k in node for k in ("matrix", "translation", "rotation", "scale")):
        raise SystemExit(f"{name} carries a transform; the solids are expected in the sub frame")
    prims = doc["meshes"][node["mesh"]]["primitives"]
    if len(prims) != 1:
        raise SystemExit(f"{name} has {len(prims)} surfaces; one expected")
    p = prims[0]
    return p, {"pos": accessor(doc, blob, p["attributes"]["POSITION"]).astype(np.float64),
               "nrm": accessor(doc, blob, p["attributes"]["NORMAL"]).astype(np.float64),
               "uv": accessor(doc, blob, p["attributes"]["TEXCOORD_0"]).astype(np.float64),
               "faces": accessor(doc, blob, p["indices"]).reshape(-1, 3).astype(np.int64)}


# ---- geometry -------------------------------------------------------------------------------------------------------

def weld(pos: np.ndarray, faces: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    u, inv = np.unique(np.round(pos, 5), axis=0, return_inverse=True)
    f = inv.reshape(-1)[faces]
    return u, f[(f[:, 0] != f[:, 1]) & (f[:, 1] != f[:, 2]) & (f[:, 0] != f[:, 2])]


def solid(pos: np.ndarray, faces: np.ndarray, what: str) -> m3.Manifold:
    m = m3.Manifold(m3.Mesh(vert_properties=np.asarray(pos, np.float32), tri_verts=np.asarray(faces, np.uint32)))
    if m.status() != m3.Error.NoError or m.volume() <= 0:
        raise SystemExit(f"{what} is not a closed solid ({m.status()})")
    return m.as_original()


def origins(mesh: m3.Mesh) -> np.ndarray:
    """For each triangle of a boolean's result, the id of the solid it came from."""
    out = np.empty(len(mesh.tri_verts), int)
    for k, oid in enumerate(mesh.run_original_id):
        out[mesh.run_index[k] // 3:mesh.run_index[k + 1] // 3] = oid
    return out


def window_prism(dome: dict, shrink: float) -> m3.Manifold:
    """The dome's oval window, shrunk, as a prism from the plane through the sphere's centre forward past the glass."""
    a = np.linspace(0, 2 * np.pi, WINDOW_SIDES, endpoint=False); reach = dome["radius"] + 0.5
    oval = Polygon(np.c_[(dome["window_half_w"] - shrink) * np.cos(a), dome["window_y"] + (dome["window_half_h"] - shrink) * np.sin(a)])
    prism = trimesh.creation.extrude_polygon(oval, reach)
    return solid(np.array(prism.vertices) + (0, 0, dome["centre_z"] - reach), prism.faces, "the window prism")


def sphere_patch(centre: np.ndarray, radius: float, region: m3.Manifold) -> dict:
    """The part of a sphere inside a region, facing the sphere's centre."""
    ball = trimesh.creation.icosphere(subdivisions=INNER_SUBDIVISIONS, radius=radius)
    whole = solid(np.array(ball.vertices) + centre, ball.faces, "a sphere")
    cut = (whole ^ region).to_mesh()
    v = np.asarray(cut.vert_properties, np.float64)[:, :3]; f = np.asarray(cut.tri_verts, np.int64)[origins(cut) == whole.original_id()]
    used, inv = np.unique(f, return_inverse=True)
    to_centre = centre - v[used]
    return {"pos": v[used], "nrm": to_centre / np.linalg.norm(to_centre, axis=1, keepdims=True), "uv": v[used][:, :2].copy(),
            "faces": inv.reshape(-1, 3)[:, ::-1]}


def carry(src: dict, tris: np.ndarray) -> dict:
    """Triangles (n, 3, 3) lying on the source mesh, with the source's UVs and normals carried across: each triangle
    takes them from the source triangle under its centre. Vertices that agree are shared."""
    mesh = trimesh.Trimesh(src["pos"], src["faces"], process=False)
    _, _, tid = trimesh.proximity.closest_point(mesh, tris.mean(1))
    corners = src["pos"][src["faces"][tid]]
    pos, nrm, uv = [], [], []
    for k in range(3):
        b = trimesh.triangles.points_to_barycentric(corners, tris[:, k])
        pos.append(tris[:, k])
        nrm.append(np.einsum("ij,ijk->ik", b, src["nrm"][src["faces"][tid]]))
        uv.append(np.einsum("ij,ijk->ik", b, src["uv"][src["faces"][tid]]))
    pos, nrm, uv = (np.stack(a, 1).reshape(-1, a[0].shape[1]) for a in (pos, nrm, uv))
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9)
    key = np.round(np.hstack([pos, nrm, uv]), 4)
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    return {"pos": pos[first], "nrm": nrm[first], "uv": uv[first], "faces": inv.reshape(-1, 3)}


def flat(tris: np.ndarray) -> dict:
    """Triangles (n, 3, 3) as a flat-shaded mesh."""
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    pos = tris.reshape(-1, 3)
    return {"pos": pos, "nrm": np.repeat(n, 3, axis=0), "uv": pos[:, :2].copy(), "faces": np.arange(len(pos)).reshape(-1, 3)}


def join(a: dict, b: dict) -> dict:
    return {"pos": np.vstack([a["pos"], b["pos"]]), "nrm": np.vstack([a["nrm"], b["nrm"]]), "uv": np.vstack([a["uv"], b["uv"]]),
            "faces": np.vstack([a["faces"], b["faces"] + len(a["pos"])])}


def distance_field(v: np.ndarray, f: np.ndarray, others: tuple[np.ndarray, np.ndarray], wall: float) -> tuple[np.ndarray, np.ndarray]:
    """A field on a grid of PITCH that is below -wall exactly in the cabin, and the grid's origin. It is the signed
    distance to the solid (negative inside), raised wherever another part reaches in through the wall, so the cabin
    also stays INTRUDER_GAP clear of those parts."""
    lo, hi = v.min(0) - 4 * PITCH, v.max(0) + 4 * PITCH
    shape = np.ceil((hi - lo) / PITCH).astype(int) + 1
    axes = [lo[k] + PITCH * np.arange(shape[k]) for k in range(3)]
    pts = np.stack(np.meshgrid(*axes, indexing="ij"), -1).reshape(-1, 3)
    out = np.empty(len(pts))
    for s in range(0, len(pts), 500_000):
        out[s:s + 500_000] = igl.signed_distance(pts[s:s + 500_000], v, f)[0]
    deep = np.flatnonzero(out < -wall + 4 * PITCH)
    for s in range(0, len(deep), 500_000):
        at = deep[s:s + 500_000]
        to_part = igl.signed_distance(pts[at], *others, sign_type=igl.SIGNED_DISTANCE_TYPE_FAST_WINDING_NUMBER)[0]
        out[at] = np.maximum(out[at], -wall + INTRUDER_GAP - to_part)
    return out.reshape(shape), lo


def capsule(x: float, y: float, w: float, h: float) -> Polygon:
    """An upright capsule w wide and h tall, centred on (x, y)."""
    r = w / 2; top, bottom = y + h / 2 - r, y - h / 2 + r
    up = [(x + r * np.cos(a), top + r * np.sin(a)) for a in np.linspace(0, np.pi, CAPSULE_ARC + 1)]
    down = [(x + r * np.cos(a), bottom + r * np.sin(a)) for a in np.linspace(np.pi, 2 * np.pi, CAPSULE_ARC + 1)]
    return Polygon(up + down)


PLANE = {0: (1, 2), 1: (2, 0), 2: (0, 1)}        # a slab across an axis: the two axes its outline is drawn in


def section(field: np.ndarray, origin: np.ndarray, axis: int, at: float, thick: float, level: float):
    """The cabin's outline that holds over the whole thickness of a slab across an axis, centred on `at`: a shapely
    shape in the PLANE axes of that axis, holes included."""
    k0 = int(np.floor((at - thick / 2 - origin[axis]) / PITCH)); k1 = int(np.ceil((at + thick / 2 - origin[axis]) / PITCH))
    worst = np.take(field, range(k0, k1 + 1), axis=axis).max(axis=axis)
    if axis == 1:
        worst = worst.T                           # (x, z) to (z, x)
    start = origin[list(PLANE[axis])]
    rings = sorted((Polygon(start + c * PITCH).buffer(0) for c in measure.find_contours(worst, level) if len(c) > 3), key=lambda r: -r.area)
    shape = Polygon()
    for r in rings:                               # a ring inside another is a hole in it
        shape = shape.symmetric_difference(r)
    return shape.simplify(0.003)


def pieces(shape) -> list[Polygon]:
    return [g for g in getattr(shape, "geoms", [shape]) if isinstance(g, Polygon) and g.area > MIN_PIECE]


def slab(shape, axis: int, at: float, thick: float) -> dict:
    """A flat-shaded slab across an axis, centred on `at`, from an outline in that axis's PLANE."""
    tris = []
    for piece in pieces(shape):
        m = trimesh.creation.extrude_polygon(piece, thick)
        t = np.array(m.triangles); t[:, :, 2] += at - thick / 2
        back = np.empty(3, int); back[[*PLANE[axis], axis]] = (0, 1, 2)
        tris.append(t[:, :, back])
    return flat(np.vstack(tris))


# ---- the build ------------------------------------------------------------------------------------------------------

def main() -> None:
    asset = Path(sys.argv[1]).resolve(); name = asset.name
    spec = json.loads((asset / "interior.json").read_text())
    wall, thick = spec["wall_m"], spec["bulkhead_m"]
    scale = spec.get("scale", 1.0)
    dome = {k: x * scale for k, x in spec["dome"].items()}       # the dome's numbers are the solid model's
    centre = np.array([0.0, dome["centre_y"], dome["centre_z"]]); radius = dome["radius"]
    doc, blob = read_glb(asset / "source" / f"{name}_solid.glb")
    scale_model(doc, blob, scale)
    hull_prim, hull = node_mesh(doc, blob, "hull__Hull")
    glass_prim, glass = node_mesh(doc, blob, "dome__Glass")
    extras = {n: node_mesh(doc, blob, n) for n in spec.get("shell_parts", [])}

    # One solid from the hull and the dome lump. The lump is grown a hair first, so its faces sit inside the hull
    # where the two touch and the join leaves no film between them.
    gp, gf = weld(glass["pos"], glass["faces"])
    gp[:, :2] = centre[:2] + (gp[:, :2] - centre[:2]) * (1 + DOME_GROW / radius)
    gp[gp[:, 2] > centre[2] - 1e-4, 2] += 2 * DOME_GROW
    h, g = solid(*weld(hull["pos"], hull["faces"]), "the hull"), solid(gp, gf, "the dome glass")
    extra_solids = {n: solid(*weld(m["pos"], m["faces"]), n) for n, (_, m) in extras.items()}
    joined = h + g
    for e in extra_solids.values():
        joined = joined + e
    both = joined.to_mesh()
    v = np.asarray(both.vert_properties, np.float64)[:, :3]; f = np.asarray(both.tri_verts, np.int64)
    came_from = origins(both); is_glass = came_from == g.original_id()
    new_hull = carry(hull, v[f[came_from == h.original_id()]])
    glass_outer = carry(glass, v[f[is_glass]])
    replaced = [(prim, carry(m, v[f[came_from == extra_solids[n].original_id()]])) for n, (prim, m) in extras.items()]
    print(f"hull: {len(hull['faces'])} -> {len(new_hull['faces'])} triangles; glass outer face: {len(glass_outer['faces'])}")

    # The cabin: everything deeper than the wall inside that solid.
    rest = [node_mesh(doc, blob, n["name"])[1] for n in doc["nodes"] if "mesh" in n and n["name"] not in ("hull__Hull", "dome__Glass", *extras, *spec.get("ignore_parts", []))]
    others = (np.vstack([m["pos"] for m in rest]), np.vstack([m["faces"] + sum(len(q["pos"]) for q in rest[:k]) for k, m in enumerate(rest)]))
    field, origin = distance_field(v, f, others, wall)
    cv, cf, _, _ = measure.marching_cubes(field, level=-wall, spacing=(PITCH,) * 3)
    cabin = max(trimesh.Trimesh(cv + origin, cf, process=True).split(only_watertight=False), key=lambda m: abs(m.volume))
    trimesh.smoothing.filter_taubin(cabin, iterations=10)
    cv, cf = fast_simplification.simplify(np.asarray(cabin.vertices, np.float32), np.asarray(cabin.faces), target_count=spec["lining_triangles"])
    cabin = trimesh.Trimesh(np.asarray(cv, np.float64), cf, process=True)
    if cabin.volume < 0:
        cabin.invert()
    cv, cf = np.array(cabin.vertices), np.array(cabin.faces)
    print(f"cabin: {cabin.volume:.1f} m3, {len(cf)} triangles, bounds {cabin.bounds.round(2).tolist()}")

    # Its surface is the lining, except behind the glass. The window's prism, shrunk by the wall, cuts the two apart:
    # inside it the inner face of the glass is a clean sphere, and the lining stops LAP further in, under the glass's
    # edge, so no gap shows between them.
    cabin_solid = solid(cv, cf, "the cabin")
    cut = (cabin_solid - window_prism(dome, wall + LAP)).to_mesh()
    lv = np.asarray(cut.vert_properties, np.float64)[:, :3]; lf = np.asarray(cut.tri_verts, np.int64)[origins(cut) == cabin_solid.original_id()]
    used, inv = np.unique(lf, return_inverse=True)
    skin = trimesh.Trimesh(lv[used], inv.reshape(-1, 3), process=False)
    lining = {"pos": lv[used], "nrm": -np.array(skin.vertex_normals), "uv": lv[used][:, [2, 1]], "faces": inv.reshape(-1, 3)[:, ::-1]}
    glass_inner = sphere_patch(centre, radius - wall - GLASS_CLEAR, window_prism(dome, wall))
    seal = sphere_patch(centre, radius - wall - SEAL_CLEAR, window_prism(dome, wall - SEAL_OUT) - window_prism(dome, wall + SEAL_IN))
    new_glass = join(glass_outer, glass_inner)
    print(f"lining: {len(lining['faces'])} triangles; glass: {len(new_glass['faces'])} ({len(glass_inner['faces'])} inner)")

    if "--sections" in sys.argv:
        ys = np.arange(-1.9, 2.0, 0.1)
        print("cabin width (m) by height y (rows) and station z (columns)")
        zs = np.arange(-2.6, 2.7, 0.4); print("    y  " + " ".join(f"{z:5.1f}" for z in zs))
        for y in ys[::-1]:
            row = []
            for z in zs:
                line = field[:, int(round((y - origin[1]) / PITCH)), int(round((z - origin[2]) / PITCH))] < -wall
                row.append(line.sum() * PITCH)
            print(f"{y:5.1f}  " + " ".join(f"{w:5.2f}" for w in row))
        print("standing room on the centreline (a band STAND_WIDTH wide): floor, ceiling and height by station z")
        i0 = int(np.floor((-STAND_WIDTH / 2 - origin[0]) / PITCH)); i1 = int(np.ceil((STAND_WIDTH / 2 - origin[0]) / PITCH))
        for z in np.arange(-2.6, 2.7, 0.2):
            clear = (field[i0:i1 + 1, :, int(round((z - origin[2]) / PITCH))] < -wall).all(axis=0)
            runs = np.flatnonzero(np.diff(np.r_[0, clear.astype(int), 0]))
            spans = sorted(((b - a) * PITCH, origin[1] + a * PITCH, origin[1] + (b - 1) * PITCH) for a, b in zip(runs[::2], runs[1::2]))
            if spans:
                print(f"  z {z:5.1f}: floor {spans[-1][1]:6.2f}  ceiling {spans[-1][2]:6.2f}  height {spans[-1][0]:5.2f}")

    # The bulkheads, each cut to the cabin's outline where it stands, and their hatches.
    levels = spec["levels_m"]; slabs: dict[str, dict] = {}; hatches: list[dict] = []; ladders: list[dict] = []
    shaft = spec.get("shaft"); tube = None
    if shaft:
        # The ladder shaft is a capsule in plan: its flat sides are the two bulkheads, its round ends face port and
        # starboard, and the ladder stands on one round end. The climber's line is where the hatches go.
        station = {b["name"]: b["z"] for b in spec["bulkheads"]}
        z0, z1 = station[shaft["fore"]] + thick / 2, station[shaft["aft"]] - thick / 2
        mid, r, sign = (z0 + z1) / 2, (z1 - z0) / 2, (-1 if shaft["ladder_side"] == "port" else 1)
        cx, half_flat = shaft.get("centre_x", 0.0), shaft["flat_m"] / 2
        tube = shapely.LineString([(mid, cx - half_flat), (mid, cx + half_flat)]).buffer(r, quad_segs=SHAFT_ARC)     # in (z, x)
        sag = r - np.sqrt(r * r - (LADDER_WIDTH / 2) ** 2)          # the round wall falls away this much at the ladder's rails
        ladder_x = cx + sign * (half_flat + r - sag)                # the ladder's wall plane: its rails' brackets reach the wall
        climb_x = ladder_x - sign * LADDER_CLIMB_LINE
        # A hatch's frame has to sit on the flat: its narrow side starts at the flat's end by the ladder, and its wide
        # side (the lamp plate) points away from the ladder.
        hatch_x = cx + sign * (half_flat - FRAME_NARROW - FRAME_GAP)
        if FRAME_NARROW + FRAME_WIDE + 2 * FRAME_GAP > 2 * half_flat + 1e-6:
            print(f"  WARNING the shaft's flat sides are {2 * half_flat:.2f} m; a hatch frame needs {FRAME_NARROW + FRAME_WIDE + 2 * FRAME_GAP:.2f} m")
    for b in spec["bulkheads"]:
        outline = max(pieces(section(field, origin, 2, b["z"], thick, -(wall - EMBED))), key=lambda g: g.area); plate = outline
        for hk in b.get("hatches", []):
            in_shaft = hk.get("x") == "shaft"
            x = hatch_x if in_shaft else hk.get("x", 0.0); y = levels[hk["level"]] + HATCH_SILL + HATCH_CLEAR[1] / 2
            if not outline.contains(shapely.box(x - HATCH_COLLAR[0] / 2, y - HATCH_COLLAR[1] / 2, x + HATCH_COLLAR[0] / 2, y + HATCH_COLLAR[1] / 2)):
                print(f"  WARNING {b['name']} {hk['level']}: the hatch collar does not fit inside the bulkhead")
            plate = plate.difference(capsule(x, y, *HATCH_CLEAR))
            aft = hk["operator"] == "aft"            # the operator's side; the leaf swings to the other
            hinge = hk.get("hinge", "left")
            if in_shaft:                             # the left-hinged scene's wide side is its +X; a turned hatch's +X is the sub's -X
                hinge = "left" if (-sign) * (1 if aft else -1) > 0 else "right"
            hatches.append({"name": f"hatch_{b['name']}_{hk['level']}", "side": hinge, "turn": not aft,
                            "at": (x, y, b["z"] + (thick / 2 if aft else -thick / 2))})
        slabs[f"Bulkhead_{b['name']}"] = slab(plate, 2, b["z"], thick)
        lo, hi = outline.bounds[:2], outline.bounds[2:]
        print(f"bulkhead {b['name']} at z {b['z']}: {hi[0] - lo[0]:.2f} m wide, y {lo[1]:.2f} to {hi[1]:.2f}, {len(slabs['Bulkhead_' + b['name']]['faces'])} triangles")

    # The shaft's two round end walls, from the cabin's floor to its roof, and one ladder the whole way up.
    if shaft:
        wt = shaft["wall_m"]
        ring = tube.buffer(wt, quad_segs=SHAFT_ARC).difference(tube).intersection(shapely.box(z0, -1e3, z1, 1e3))
        lo_y, hi_y = cabin_solid.bounding_box()[1] - 1.0, cabin_solid.bounding_box()[4] + 1.0
        for side, k in (("port", -1), ("starboard", 1)):
            end = ring.intersection(shapely.box(-1e3, min(cx + k * half_flat, k * 1e3), 1e3, max(cx + k * half_flat, k * 1e3)))
            raw = slab(end, 1, (lo_y + hi_y) / 2, hi_y - lo_y)
            whole = solid(*weld(raw["pos"], raw["faces"]), f"the shaft's {side} end")
            cut = (whole ^ cabin_solid).to_mesh()
            slabs[f"ShaftWall_{side}"] = flat(np.asarray(cut.vert_properties, np.float64)[:, :3][np.asarray(cut.tri_verts, np.int64)])
        foot = min(levels.values())
        column = field[int(round((climb_x - origin[0]) / PITCH)), :, int(round((mid - origin[2]) / PITCH))] < -wall
        roof = origin[1] + np.flatnonzero(column).max() * PITCH
        rungs = int((roof - foot) / LADDER_PITCH)
        ladders.append({"name": "ladder_shaft", "at": (ladder_x, foot, mid), "sign": sign, "rungs": rungs})
        print(f"shaft: {2 * r:.2f} m fore to aft, {2 * (half_flat + r):.2f} m across; ladder of {rungs} rungs from y {foot} to {foot + rungs * LADDER_PITCH:.2f} (roof {roof:.2f}); "
              f"climber's line x {climb_x:.3f}, hatches at x {hatch_x:.3f} ({abs(hatch_x - climb_x):.2f} m to the side of it)")

    # The decks: the cabin's outline in plan at each level. The shaft has a floor (the lowest deck) and no other.
    deck = spec["deck_m"]
    for d in spec.get("decks", []):
        y = levels[d["level"]]
        t = d.get("thick_m", deck)                   # cut to the cabin at the walking surface, so the floor reaches the lining
        outline = section(field, origin, 1, y - PITCH / 2, PITCH, -(wall - DECK_EMBED))
        fore, aft = d.get("z", [None, None])
        outline = outline.intersection(shapely.box(-1e3 if fore is None else fore, -1e3, 1e3 if aft is None else aft, 1e3))
        if tube is not None and y > min(levels.values()):
            outline = outline.difference(tube)
        slabs[f"Deck_{d['level']}"] = slab(outline, 1, y - t / 2, t)
        print(f"deck {d['level']} at y {y}: {sum(g.area for g in pieces(outline)):.1f} m2, {len(slabs['Deck_' + d['level']]['faces'])} triangles")

    # The model, with the shell's meshes replaced.
    for prim, mesh in [(hull_prim, new_hull), (glass_prim, new_glass), *replaced]:
        new = primitive(doc, blob, mesh)
        prim["attributes"], prim["indices"] = new["attributes"], new["indices"]
    write_glb(asset / f"{name}.glb", doc, prune(doc, blob))

    # The interior mesh.
    idoc: dict = {"asset": {"version": "2.0", "generator": "template_fit/interior.py"}, "scene": 0, "scenes": [{"nodes": []}],
                  "nodes": [], "meshes": [], "accessors": [], "bufferViews": []}
    iblob = bytearray()
    for node, mesh in [("Lining", lining), ("DomeSeal", seal)] + list(slabs.items()):
        idoc["meshes"].append({"name": node, "primitives": [primitive(idoc, iblob, mesh)]})
        idoc["nodes"].append({"name": node, "mesh": len(idoc["meshes"]) - 1}); idoc["scenes"][0]["nodes"].append(len(idoc["nodes"]) - 1)
    write_glb(asset / f"{name}_interior.glb", idoc, iblob)

    # The interior scene.
    def res(path: Path) -> str:
        return "res://" + path.relative_to(REPO).as_posix()
    sides = sorted({hk["side"] for hk in hatches})
    lines = ["[gd_scene format=3]", "", f'[ext_resource type="PackedScene" path="{res(asset / (name + "_interior.glb"))}" id="model"]',
             f'[ext_resource type="Material" path="{PANEL_ROLE}" id="panel"]']
    lines += [f'[ext_resource type="PackedScene" path="{HATCH[s]}" id="hatch_{s}"]' for s in sides]
    lines += [f'[ext_resource type="PackedScene" path="{LADDER}" id="ladder"]'] if ladders else []
    lines += ["", f'[node name="{name}_interior" type="Node3D"]', "", '[node name="Model" parent="." instance=ExtResource("model")]', ""]
    for node in idoc["nodes"]:
        lines += [f'[node name="{node["name"]}" parent="Model"]', 'surface_material_override/0 = ExtResource("panel")', ""]
    for hk in hatches:
        s = -1 if hk["turn"] else 1
        lines += [f'[node name="{hk["name"]}" parent="." instance=ExtResource("hatch_{hk["side"]}")]',
                  f'transform = Transform3D({s}, 0, 0, 0, 1, 0, 0, 0, {s}, {hk["at"][0]:.4f}, {hk["at"][1]:.4f}, {hk["at"][2]:.4f})', ""]
    for ld in ladders:                               # the ladder's frame: its wall on Z = 0, standing out along +Z
        s = -ld["sign"]
        # Not climbable yet: a climb runs foot to head, and this one has to stop at a hatch on the way (a game change).
        lines += [f'[node name="{ld["name"]}" parent="." instance=ExtResource("ladder")]',
                  f'transform = Transform3D(0, 0, {s}, 0, 1, 0, {-s}, 0, 0, {ld["at"][0]:.4f}, {ld["at"][1]:.4f}, {ld["at"][2]:.4f})',
                  f'rungs = {ld["rungs"]}', "climbable = false", ""]
    lines += ['[editable path="Model"]', ""]
    (asset / f"{name}_interior.tscn").write_text("\n".join(lines))

    # The model's scene: glass on the palette role, and the interior instanced.
    scene = asset / f"{name}.tscn"; text = scene.read_text()
    old = f'[ext_resource type="Material" path="{res(asset / "materials" / "dome__glass.tres")}" id="dome__glass"]'
    text = text.replace(old, f'[ext_resource type="Material" path="{GLASS_ROLE}" id="dome__glass"]')
    if 'id="interior"' not in text:
        ext = f'[ext_resource type="PackedScene" path="{res(asset / (name + "_interior.tscn"))}" id="interior"]\n'
        text = text.replace(f'\n[node name="{name}" type="Node3D"]', f'{ext}\n[node name="{name}" type="Node3D"]')
        text = text.replace('[editable path="Model"]', '[node name="Interior" parent="." instance=ExtResource("interior")]\n\n[editable path="Model"]')
    scene.write_text(text)
    (asset / "materials" / "dome__glass.tres").unlink(missing_ok=True)
    print(f"wrote {name}.glb, {name}_interior.glb, {name}_interior.tscn, {name}.tscn; {len(hatches)} hatches")


if __name__ == "__main__":
    main()
