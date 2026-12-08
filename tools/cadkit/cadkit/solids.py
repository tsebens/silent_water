"""CAD solids to game meshes: build123d shapes, tessellated flat-shaded, coloured by palette role, written as GLB.

A GLB holds every static solid of a scene that shares one frame: one mesh, one surface per palette role
(docs/palette.md), each surface's material named by its role. On import into Godot the shared post-import script
swaps each for the role's shared material, so a palette change reaches every asset with no rebuild. A moving part gets
its own GLB, modelled in its own frame with its motion axis through the origin.

Low-poly by construction: round things are prisms with an explicit side count, and edges are chamfered, never
filleted. Every build script checks its solids against its brief with `expect` before anything is written.
"""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

import json
import struct

import build123d as bd
import numpy as np
from OCP.BRepMesh import BRepMesh_IncrementalMesh
from OCP.BRepTools import BRepTools

from cadkit import library, wear as wear_stage

IMPORT_SCRIPT = "res://assets/import/vertex_color_import.gd"


def tessellate(shape: bd.Shape, tol_mm: float = 0.2, ang: float = 0.5) -> tuple[np.ndarray, np.ndarray]:
    # Reproducible: drop whatever triangulation the shape (or a face it shares with an earlier scene) carries, then
    # mesh it here, serially, so the result depends on this shape and these tolerances only.
    BRepTools.Clean_s(shape.wrapped)
    BRepMesh_IncrementalMesh(shape.wrapped, tol_mm, True, ang, False)  # as build123d meshes: relative=True, parallel off
    verts, tris = shape.tessellate(tolerance=tol_mm, angular_tolerance=ang)
    return np.array([[v.X, v.Y, v.Z] for v in verts]) / 1000.0, np.array(tris, dtype=np.int64)



def ngon_prism(sides: int, radius_mm: float, height_mm: float, rotation_deg: float = 0.0) -> bd.Part:
    """A polygonal 'cylinder' along +Z from z=0: explicit segment count, so the game mesh stays low-poly."""
    with bd.BuildPart() as b:
        with bd.BuildSketch():
            bd.RegularPolygon(radius_mm, sides, rotation=rotation_deg)
        bd.extrude(amount=height_mm)
    return b.part



@dataclass
class Solid:
    shape: bd.Shape          # mm, in the GLB's frame
    role: str                # a palette role: a file in assets/palette/roles/
    bind: object = None      # a cadkit.skeleton Rigid or Chain, for a scene with a skeleton
    shading: str = "flat"    # "flat", or "smooth": welded vertices share an averaged normal within `crease_deg`
    crease_deg: float = 40.0 # smooth only: faces meeting at a sharper angle keep separate normals at that vertex
    wear_source: bool = False  # a control or handle that hands touch: wear rises around it (cadkit.wear), in scenes that opt in


def srgb_to_linear(rgb: tuple[float, float, float]) -> tuple[float, ...]:
    """Palette values are sRGB (as a colour picker shows them); glTF colour factors are linear."""
    return tuple(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb)


def expect_in_front(solids: list["Solid"], what: str) -> None:
    """A panel part must not reach behind its mount face (Z=0): the panel it sits on has no hole for it."""
    for s in solids:
        z0 = s.shape.bounding_box().min.Z
        expect(z0 >= -0.01, f"{what}: a {s.role} solid reaches {z0:.1f} mm behind the mount face")


def smooth_normals(pos: np.ndarray, crease_deg: float = 40.0) -> np.ndarray:
    """Per-corner normals for one solid's triangles (pos: (3k, 3), three corners per triangle). Corners at the same
    position (welded to 1e-4 mm) get the area-weighted average normal of the incident faces whose own normal lies
    within `crease_deg` of the corner's face; faces meeting at a sharper angle stay hard there."""
    tri = pos.astype(np.float64).reshape(-1, 3, 3)
    raw = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])   # length is twice the area
    length = np.linalg.norm(raw, axis=1, keepdims=True)
    face = raw / np.maximum(length, 1e-30)
    _, group = np.unique(np.round(pos.astype(np.float64) * 1e7).astype(np.int64), axis=0, return_inverse=True)
    group = group.reshape(-1)
    corner_face = np.repeat(np.arange(len(tri)), 3)
    cos_min = np.cos(np.radians(crease_deg))
    out = np.repeat(face, 3, axis=0)
    order = np.argsort(group, kind="stable")
    bounds = np.flatnonzero(np.diff(group[order])) + 1
    for members in np.split(order, bounds):
        if len(members) < 2:
            continue
        fid = corner_face[members]
        fn, w = face[fid], raw[fid]
        near = fn @ fn.T >= cos_min - 1e-9                         # [i, j]: face j counts at corner i
        avg = near.astype(float) @ w
        norm = np.linalg.norm(avg, axis=1, keepdims=True)
        ok = (norm[:, 0] > 1e-30) & (length[fid, 0] > 1e-30)
        out[members[ok]] = avg[ok] / norm[ok]
        sliver = length[fid, 0] <= 1e-30                           # a zero-area face has no normal: borrow its neighbours'
        total = w.sum(axis=0)
        if sliver.any() and np.linalg.norm(total) > 1e-30:
            out[members[sliver]] = total / np.linalg.norm(total)
    return out.astype(np.float32)


def _solid_corners(s: Solid, tol_mm: float, ang: float, smooth_tol_mm: float | None,
                   smooth_ang: float | None, wear_sources: list | None = None) -> tuple:
    """One solid's triangle corners (3k, 3) in metres, their normals (flat per face, or smooth) and their wear weight.
    The weight is None unless `wear_sources` is a list (possibly empty): then the corners are the wear stage's
    edge-band subdivision of the solid's triangles (cadkit.wear)."""
    if s.shading not in ("flat", "smooth"):
        raise ValueError(f"shading {s.shading!r} is not 'flat' or 'smooth'")
    smooth = s.shading == "smooth"
    v, t = tessellate(s.shape, smooth_tol_mm if smooth and smooth_tol_mm is not None else tol_mm,
                      smooth_ang if smooth and smooth_ang is not None else ang)
    pos = v[t].reshape(-1, 3)
    w = None
    if wear_sources is not None:
        pos, w = wear_stage.apply(pos, wear_sources)
    if smooth:
        return pos.astype(np.float32), smooth_normals(pos.astype(np.float32), s.crease_deg), w
    return pos, None, w


def _flat_normals(pos: np.ndarray) -> np.ndarray:
    tri = pos.reshape(-1, 3, 3)
    n = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    return np.repeat(n, 3, axis=0).astype(np.float32)


def _merge_normals(chunks: list[tuple[np.ndarray, np.ndarray]]) -> tuple[np.ndarray, np.ndarray]:
    """Per-role merge of (positions, normals or None for flat): flat chunks are computed as they always were."""
    pos = np.concatenate([c[0] for c in chunks]).astype(np.float32)
    if all(c[1] is None for c in chunks):
        return pos, _flat_normals(pos)
    return pos, np.concatenate([_flat_normals(c[0].astype(np.float32)) if c[1] is None else c[1] for c in chunks])


def surfaces(solids: list[Solid], tol_mm: float = 0.2, ang: float = 0.5, smooth_tol_mm: float | None = None,
             smooth_ang: float | None = None, wear: bool = False) -> list[tuple]:
    """One surface per role, in order of first use: (role, positions in metres (n, 3), normals (n, 3)), three vertices
    per triangle. Normals are the face normals, except in a solid with `shading="smooth"` (see `smooth_normals`), which
    may be tessellated more coarsely with `smooth_tol_mm` / `smooth_ang`.

    With `wear=True` (a scene that opts in) each surface also carries a fourth element, the wear weight per vertex
    (cadkit.wear), and the triangles are subdivided along edges where it varies."""
    known = library.roles()
    sources = wear_stage.sources_mm([s.shape for s in solids if s.wear_source]) if wear else None
    by_role: dict[str, list] = {}
    for s in solids:
        if s.role not in known:
            raise ValueError(f"role {s.role!r} is not a palette role: {sorted(known)}")
        by_role.setdefault(s.role, []).append(_solid_corners(s, tol_mm, ang, smooth_tol_mm, smooth_ang, sources))
    out = []
    for role, chunks in by_role.items():
        pos, nrm = _merge_normals([(c[0], c[1]) for c in chunks])
        out.append((role, pos, nrm, np.concatenate([c[2] for c in chunks])) if wear else (role, pos, nrm))
    return out


def skinned_surfaces(solids: list[Solid], skel, tol_mm: float = 0.2, ang: float = 0.5,
                     smooth_tol_mm: float | None = None, smooth_ang: float | None = None) -> list[tuple]:
    """`surfaces`, with each vertex's skin kept through the per-role merge:
    (role, positions, normals, joints (n, 4) uint16, weights (n, 4) float32). Every solid must be bound."""
    known = library.roles()
    by_role: dict[str, list] = {}
    for s in solids:
        if s.role not in known:
            raise ValueError(f"role {s.role!r} is not a palette role: {sorted(known)}")
        if s.bind is None:
            raise ValueError(f"a {s.role} solid has no bone binding, but the scene has a skeleton")
        pos, nrm, _ = _solid_corners(s, tol_mm, ang, smooth_tol_mm, smooth_ang)
        j, w = skel.weights(s.bind, pos * 1000.0)
        by_role.setdefault(s.role, []).append((pos, nrm, j, w))
    out = []
    for role, chunks in by_role.items():
        pos, nrm = _merge_normals([(c[0], c[1]) for c in chunks])
        out.append((role, pos, nrm, np.concatenate([c[2] for c in chunks]), np.concatenate([c[3] for c in chunks])))
    return out


def write_glb(path: Path, node_name: str, surfs: list[tuple], skel=None, rest_coords: bool = False) -> None:
    """A GLB with one node and one mesh holding a primitive per surface, its material named by the role.
    With a skeleton, surfaces are `skinned_surfaces` tuples and the file also holds joint nodes in their hierarchy and a
    skin the mesh node points at (joints, inverse bind matrices; JOINTS_0 and WEIGHTS_0 on each primitive).
    `rest_coords=True` (organics) adds each vertex's rest-pose position in metres as TEXCOORD_0 = (x, y) and
    TEXCOORD_1 = (z, 0), so a surface texture can stick to the body while the skeleton moves it."""
    blob, views, accessors, prims, materials = bytearray(), [], [], [], []

    def add(data: bytes, target: int | None) -> int:
        while len(blob) % 4:
            blob.append(0)
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)})
        if target is not None:
            views[-1]["target"] = target
        blob.extend(data)
        return len(views) - 1

    for surf in surfs:
        role, pos, nrm = surf[:3]
        count = len(pos)
        big = count > 65535
        idx = np.arange(count, dtype=np.uint32 if big else np.uint16)
        a_pos = len(accessors)
        accessors.append({"bufferView": add(pos.tobytes(), 34962), "componentType": 5126, "count": count, "type": "VEC3",
                          "min": [float(x) for x in pos.min(axis=0)], "max": [float(x) for x in pos.max(axis=0)]})
        accessors.append({"bufferView": add(nrm.tobytes(), 34962), "componentType": 5126, "count": count, "type": "VEC3"})
        accessors.append({"bufferView": add(idx.tobytes(), 34963), "componentType": 5125 if big else 5123,
                          "count": count, "type": "SCALAR"})
        uv_acc = []
        if rest_coords:
            p32 = np.ascontiguousarray(pos, dtype=np.float32)
            uv0 = np.ascontiguousarray(p32[:, :2])
            uv1 = np.zeros((count, 2), dtype=np.float32)
            uv1[:, 0] = p32[:, 2]
            for uv in (uv0, uv1):
                uv_acc.append(len(accessors))
                accessors.append({"bufferView": add(uv.tobytes(), 34962), "componentType": 5126, "count": count,
                                  "type": "VEC2"})
        if skel is None and len(surf) > 3:     # wear weight: COLOR_0, white, with the weight as alpha
            col = np.ones((count, 4), dtype=np.float32)
            col[:, 3] = surf[3]
            prims_color = len(accessors)
            accessors.append({"bufferView": add(col.tobytes(), 34962), "componentType": 5126, "count": count,
                              "type": "VEC4"})
        else:
            prims_color = None
        rgb = srgb_to_linear(library.role_preview(role))
        materials.append({"name": role, "pbrMetallicRoughness": {
            "baseColorFactor": [round(c, 6) for c in rgb] + [1.0], "metallicFactor": 0.0, "roughnessFactor": 0.8}})
        prims.append({"attributes": {"POSITION": a_pos, "NORMAL": a_pos + 1}, "indices": a_pos + 2,
                      "material": len(materials) - 1})
        if prims_color is not None:
            prims[-1]["attributes"]["COLOR_0"] = prims_color
        for k, a in enumerate(uv_acc):
            prims[-1]["attributes"][f"TEXCOORD_{k}"] = a
        if skel is not None:
            prims[-1]["attributes"]["JOINTS_0"] = len(accessors)
            accessors.append({"bufferView": add(np.ascontiguousarray(surf[3], dtype=np.uint16).tobytes(), 34962),
                              "componentType": 5123, "count": count, "type": "VEC4"})
            prims[-1]["attributes"]["WEIGHTS_0"] = len(accessors)
            accessors.append({"bufferView": add(np.ascontiguousarray(surf[4], dtype=np.float32).tobytes(), 34962),
                              "componentType": 5126, "count": count, "type": "VEC4"})
    nodes = [{"name": node_name, "mesh": 0}]
    scene_nodes = [0]
    extra = {}
    if skel is not None:
        heads = [np.array(b.head) / 1000.0 for b in skel.bones]
        ibm = np.zeros((len(heads), 16), dtype=np.float32)
        ibm[:, [0, 5, 10, 15]] = 1.0
        ibm[:, 12:15] = -np.array(heads)
        a_ibm = len(accessors)
        accessors.append({"bufferView": add(ibm.tobytes(), None), "componentType": 5126, "count": len(heads),
                          "type": "MAT4"})
        for i, b in enumerate(skel.bones):
            at_ = heads[i] - (heads[skel.index(b.parent)] if b.parent else 0.0)
            nodes.append({"name": b.name, "translation": [float(x) for x in at_]})
        for i, b in enumerate(skel.bones):
            if b.parent is None:
                scene_nodes.append(1 + i)
            else:
                nodes[1 + skel.index(b.parent)].setdefault("children", []).append(1 + i)
        nodes[0]["skin"] = 0
        extra["skins"] = [{"name": node_name, "joints": [1 + i for i in range(len(heads))],
                           "inverseBindMatrices": a_ibm}]
    while len(blob) % 4:
        blob.append(0)
    doc = {"asset": {"version": "2.0", "generator": "cadkit"}, "scene": 0, "scenes": [{"nodes": scene_nodes}],
           "nodes": nodes, "meshes": [{"name": node_name, "primitives": prims}], **extra,
           "materials": materials, "buffers": [{"byteLength": len(blob)}], "bufferViews": views, "accessors": accessors}
    js = json.dumps(doc, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    body = struct.pack("<I4s", len(js), b"JSON") + js + struct.pack("<I4s", len(blob), b"BIN\0") + bytes(blob)
    path.write_bytes(struct.pack("<4sII", b"glTF", 2, 12 + len(body)) + body)


def read_glb(path: Path) -> dict:
    """What a GLB holds, for comparing: {"bounds": [[min], [max]], "surfaces": {material name: triangles}}."""
    data = Path(path).read_bytes()
    jlen = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:20 + jlen])
    surf, lo, hi, coords = {}, [], [], []
    blob = data[20 + jlen + 8:]
    for mesh in doc["meshes"]:
        for p in mesh["primitives"]:
            name = doc["materials"][p["material"]]["name"] if "material" in p else ""
            n = doc["accessors"][p["indices"]]["count"] if "indices" in p else doc["accessors"][p["attributes"]["POSITION"]]["count"]
            surf[name] = surf.get(name, 0) + n // 3
            acc = doc["accessors"][p["attributes"]["POSITION"]]
            lo.append(acc["min"])
            hi.append(acc["max"])
            at_ = p["attributes"]
            if "TEXCOORD_0" in at_ and "TEXCOORD_1" in at_:
                c0, c1 = _accessor(doc, blob, at_["TEXCOORD_0"]), _accessor(doc, blob, at_["TEXCOORD_1"])
                coords.append(np.column_stack([c0[:, 0], c0[:, 1], c1[:, 0]]).astype(float))
    out = {"bounds": [np.min(lo, axis=0).tolist(), np.max(hi, axis=0).tolist()], "surfaces": surf}
    if coords:
        out["rest_coords"] = np.concatenate(coords)     # (n, 3) metres: TEXCOORD_0 = (x, y), TEXCOORD_1.x = z
    if doc.get("skins"):
        skin = doc["skins"][0]
        nodes = doc["nodes"]
        parent = {c: i for i, n in enumerate(nodes) for c in n.get("children", [])}
        out["bones"] = [{"name": nodes[j]["name"], "parent": nodes[parent[j]]["name"] if j in parent else None,
                         "translation": nodes[j].get("translation", [0.0, 0.0, 0.0])} for j in skin["joints"]]
        out["skin"] = {"joints": [nodes[j]["name"] for j in skin["joints"]],
                       "inverse_bind_matrices": doc["accessors"][skin["inverseBindMatrices"]]["count"]}
    return out


def _accessor(doc: dict, blob: bytes, idx: int) -> np.ndarray:
    acc = doc["accessors"][idx]
    view = doc["bufferViews"][acc["bufferView"]]
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[acc["type"]]
    dtype = {5126: np.float32, 5123: np.uint16, 5125: np.uint32}[acc["componentType"]]
    a = np.frombuffer(blob, dtype, acc["count"] * width, view.get("byteOffset", 0) + acc.get("byteOffset", 0))
    return a.reshape(acc["count"], width) if width > 1 else a


def read_skinned(path: Path) -> dict:
    """A skinned GLB's data for checking and posing: {"surfaces": [{"role", "pos" (metres), "joints", "weights",
    "indices"}], "bones": [{"name", "parent", "head" (metres, world at rest), "ibm_t" (inverse bind translation)}]}.
    Raises ValueError if the file has no skin."""
    data = Path(path).read_bytes()
    jlen = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:20 + jlen])
    blob = data[20 + jlen + 8:]
    if not doc.get("skins"):
        raise ValueError(f"{path} is not skinned")
    skin, nodes = doc["skins"][0], doc["nodes"]
    parent = {c: i for i, n in enumerate(nodes) for c in n.get("children", [])}

    def world(j: int) -> np.ndarray:
        t = np.array(nodes[j].get("translation", [0.0, 0.0, 0.0]), dtype=float)
        return t + (world(parent[j]) if j in parent else 0.0)

    ibm = _accessor(doc, blob, skin["inverseBindMatrices"])
    bones = [{"name": nodes[j]["name"], "parent": nodes[parent[j]]["name"] if j in parent else None,
              "head": world(j), "ibm_t": ibm[i, 12:15].astype(float)} for i, j in enumerate(skin["joints"])]
    out = []
    for p in doc["meshes"][0]["primitives"]:
        at_ = p["attributes"]
        if "JOINTS_0" not in at_ or "WEIGHTS_0" not in at_:
            raise ValueError(f"{path}: a primitive has no JOINTS_0/WEIGHTS_0")
        out.append({"role": doc["materials"][p["material"]]["name"],
                    "pos": _accessor(doc, blob, at_["POSITION"]).astype(float),
                    "normals": _accessor(doc, blob, at_["NORMAL"]).astype(float) if "NORMAL" in at_ else None,
                    "joints": _accessor(doc, blob, at_["JOINTS_0"]),
                    "weights": _accessor(doc, blob, at_["WEIGHTS_0"]),
                    "indices": _accessor(doc, blob, p["indices"]),
                    "rest_coords": (np.column_stack([_accessor(doc, blob, at_["TEXCOORD_0"]),
                                                     _accessor(doc, blob, at_["TEXCOORD_1"])[:, 0]]).astype(float)
                                    if "TEXCOORD_0" in at_ and "TEXCOORD_1" in at_ else None)})
    return {"surfaces": out, "bones": bones}


def export_solids_glb(solids: list[Solid], path: Path, node_name: str, tol_mm: float = 0.2, ang: float = 0.5,
                      skeleton=None, smooth_tol_mm: float | None = None, smooth_ang: float | None = None,
                      wear: bool = False, bake: dict | None = None) -> dict:
    """Write a GLB of the solids (one node, one surface per role) and its Godot .import. Returns triangles and bbox.
    With a skeleton the solids must be bound and the GLB is skinned; the report then also lists the bone names.
    Scenes under the organics group also get rest-pose coordinates (see `write_glb`).
    `wear=True` opts the scene in to wear (cadkit.wear): COLOR_0 alpha holds the weight. Not for skinned scenes.
    `bake={"target_triangles": N, "cap": M, "fillet_mm": r}` opts the scene in to the bake (cadkit.bake): edges are
    filleted, the high-poly goes to the git-ignored `.asset_work/bake/`, and the GLB is tessellated to about N triangles
    (`tol_mm`, `ang` and the smooth tolerances are then ignored); Blender then bakes `<stem>_{normal,ao,edges}.png` beside the
    GLB and writes the UVs into it (`cadkit.blender_bake`). Not for a skinned scene or together with `wear`."""
    if wear and skeleton is not None:
        raise ValueError("wear is not supported for a skinned scene")
    baked = None
    if bake is not None:
        if skeleton is not None or wear:
            raise ValueError("bake is not supported for a skinned scene or together with wear")
        from cadkit import bake as bake_stage    # imported here: bake imports this module
        surfs, baked = bake_stage.bake(solids, bake, path.parent.name, path.stem)
    elif skeleton is None:
        surfs = surfaces(solids, tol_mm, ang, smooth_tol_mm, smooth_ang, wear)
    else:
        surfs = skinned_surfaces(solids, skeleton, tol_mm, ang, smooth_tol_mm, smooth_ang)
    path.parent.mkdir(parents=True, exist_ok=True)
    write_glb(path, node_name, surfs, skeleton, rest_coords=path.parent.parent.name == "organics")
    res = library.res(path)
    library.note(path)
    imp = Path(str(path) + ".import")
    if not imp.exists():
        imp.write_text(f'[remap]\n\nimporter="scene"\nimporter_version=1\ntype="PackedScene"\n\n[deps]\n\n'
                       f'source_file="{res}"\n\n[params]\n\nimport_script/path="{IMPORT_SCRIPT}"\n')
    if baked is not None:
        from cadkit import blender_bake
        blender_bake.bake_maps(path, Path(baked["high_poly"]))
    allpos = np.concatenate([sf[1] for sf in surfs])
    lo, hi = allpos.min(axis=0), allpos.max(axis=0)
    rep = {"glb": res, "triangles": int(len(allpos) // 3), "bbox_m": [lo.round(4).tolist(), hi.round(4).tolist()]}
    if skeleton is not None:
        rep["bones"] = skeleton.names()
    if baked is not None:
        rep["bake"] = {k: baked[k] for k in ("target_triangles", "cap", "tol_mm", "ang")}
    return rep


def at(shape: bd.Shape, x: float = 0.0, y: float = 0.0, z: float = 0.0, rx: float = 0.0, ry: float = 0.0, rz: float = 0.0) -> bd.Shape:
    """Move a shape (mm, degrees about X, then Y, then Z)."""
    return shape.moved(bd.Location((x, y, z), (rx, ry, rz)))


def box(w: float, h: float, d: float, chamfer_mm: float = 0.0, base_z: bool = True) -> bd.Part:
    """A box w (X) by h (Y) by d (Z), centred in X and Y, from Z=0 to d (or centred in Z), edges chamfered."""
    b = bd.Box(w, h, d, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN if base_z else bd.Align.CENTER))
    return bd.chamfer(b.edges(), chamfer_mm) if chamfer_mm > 0 else b


def prism(sides: int, radius: float, height: float, chamfer_top: float = 0.0, rotation_deg: float | None = None) -> bd.Part:
    """A polygonal cylinder along +Z from Z=0 with an explicit side count (low-poly by construction).

    `radius` is to the corners. By default a flat faces +X and +Y, so the bounding box is narrower than 2 * radius
    (0.924 of it for 8 sides); a part's footprint is the corner-to-corner figure, 2 * radius."""
    p = ngon_prism(sides, radius, height, rotation_deg if rotation_deg is not None else 180.0 / sides)
    if chamfer_top > 0:
        p = bd.chamfer(p.faces().sort_by(bd.Axis.Z)[-1].edges(), chamfer_top)
    return p


class GeometryError(AssertionError):
    pass


def expect(cond: bool, what: str) -> None:
    """A geometric assertion against the brief. Every scene's build must pass all of them before it writes files."""
    if not cond:
        raise GeometryError(what)


def bbox_mm(shape: bd.Shape) -> tuple[tuple[float, float, float], tuple[float, float, float]]:
    b = shape.bounding_box()
    return (tuple(round(c, 2) for c in b.min), tuple(round(c, 2) for c in b.max))
