"""Drift-tolerant comparison of generated files (#2025): noise passes, real changes are named."""
import copy
import json
import struct

import numpy as np
import pytest
import yaml

from cadkit import build, drift
from cadkit.solids import Solid, box, export_solids_glb
from tests.test_build import tree, write_scene  # noqa: F401  (the fake tree fixture)


@pytest.fixture(autouse=True)
def models_root(tmp_path):
    from cadkit import library
    library.set_root(tmp_path)
    yield
    library.set_root(library.MODELS)


def make_glb(path, width=50, roles=("trim_black",)):
    solids = [Solid(box(width + 10 * i, 10, 10), role) for i, role in enumerate(roles)]
    export_solids_glb(solids, path, "N")
    return path.read_bytes()


def unpack(data):
    jlen = struct.unpack_from("<I", data, 12)[0]
    return json.loads(data[20:20 + jlen]), bytearray(data[20 + jlen + 8:])


def pack(doc, blob):
    j = json.dumps(doc, separators=(",", ":")).encode()
    j += b" " * (-len(j) % 4)
    b = bytes(blob) + b"\0" * (-len(blob) % 4)
    return (b"glTF" + struct.pack("<II", 2, 12 + 8 + len(j) + 8 + len(b)) + struct.pack("<I", len(j)) + b"JSON" + j
            + struct.pack("<I", len(b)) + b"BIN\0" + b)


def attr_view(doc, blob, name, prim=0):
    acc = doc["accessors"][doc["meshes"][0]["primitives"][prim]["attributes"][name]]
    view = doc["bufferViews"][acc["bufferView"]]
    off = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    width = {"VEC2": 2, "VEC3": 3}[acc["type"]]
    return np.frombuffer(blob, np.float32, acc["count"] * width, off).reshape(acc["count"], width)


def nudged(data, name, delta, vertex=0, prim=0):
    doc, blob = unpack(data)
    attr_view(doc, blob, name, prim)[vertex, 0] += delta      # writes through to blob
    return pack(doc, blob)


@pytest.fixture
def glb(tmp_path):
    return make_glb(tmp_path / "a.glb", roles=("trim_black", "interior_panel"))


def test_identical_and_sub_tolerance_noise_compare_equal(glb):
    assert drift.glb_problems(glb, glb) == []
    noisy = nudged(glb, "POSITION", drift.POSITION_TOL_M / 2)
    noisy = nudged(noisy, "NORMAL", drift.NORMAL_TOL / 2)
    assert noisy != glb and drift.glb_problems(glb, noisy) == []


def test_a_moved_vertex_is_reported_with_the_size_and_the_limit(glb):
    out = drift.glb_problems(glb, nudged(glb, "POSITION", 0.0032))
    assert out and all("mesh " in p for p in out)
    assert any("surface differs" in p and "limit 0.3 mm" in p for p in out)


def test_normals_beyond_tolerance_are_reported(glb):
    bent = glb
    for vertex in range(4, 24):                       # a face whose normal is not along x, so the nudge turns it
        bent = nudged(bent, "NORMAL", 0.3, vertex)
    out = drift.glb_problems(glb, bent)
    assert any("shading normals differ" in p and "limit 2 degrees" in p for p in out)


def test_a_renamed_node_a_changed_material_role_and_an_added_primitive_are_reported(glb):
    doc, blob = unpack(glb)
    renamed = copy.deepcopy(doc)
    renamed["nodes"][0]["name"] = "Other"
    out = drift.glb_problems(glb, pack(renamed, blob))
    assert any("nodes[0].name" in p and "'N'" in p and "'Other'" in p for p in out)

    role = copy.deepcopy(doc)
    role["materials"][0]["name"] = "hull_red"
    out = drift.glb_problems(glb, pack(role, blob))
    assert any("materials[0].name" in p and "hull_red" in p for p in out)

    added = copy.deepcopy(doc)
    added["meshes"][0]["primitives"].append(copy.deepcopy(added["meshes"][0]["primitives"][0]))
    out = drift.glb_problems(glb, pack(added, blob))
    assert any("primitives" in p and "count differs (2 committed, 3 rebuilt)" in p for p in out)


def test_a_changed_joint_name_is_reported(glb):
    doc, blob = unpack(glb)
    doc["nodes"].append({"name": "Bone"})
    doc["nodes"][0]["children"] = [len(doc["nodes"]) - 1]
    doc["skins"] = [{"joints": [len(doc["nodes"]) - 1], "name": "rig"}]
    skinned = pack(doc, blob)
    other = copy.deepcopy(doc)
    other["nodes"][-1]["name"] = "Bone2"
    assert drift.glb_problems(skinned, skinned) == []
    out = drift.glb_problems(skinned, pack(other, blob))
    assert any("Bone" in p and "Bone2" in p for p in out)


def test_a_changed_vertex_count_is_reported(tmp_path):
    a = make_glb(tmp_path / "a.glb", width=50)
    b_path = tmp_path / "b.glb"
    export_solids_glb([Solid(box(50, 10, 10), "trim_black"), Solid(box(5, 5, 5), "trim_black")], b_path, "N")
    out = drift.glb_problems(a, b_path.read_bytes())
    assert any("triangle count differs" in p or "surface area differs" in p for p in out)


def test_float_noise_in_a_node_transform_passes_and_a_real_move_fails(glb):
    doc, blob = unpack(glb)
    doc["nodes"][0]["translation"] = [0.0, 0.0, 0.0]
    base = pack(doc, blob)
    doc["nodes"][0]["translation"] = [drift.POSITION_TOL_M / 2, 0.0, 0.0]
    assert drift.glb_problems(base, pack(doc, blob)) == []
    doc["nodes"][0]["translation"] = [0.01, 0.0, 0.0]
    out = drift.glb_problems(base, pack(doc, blob))
    assert any("translation differs by up to 10 mm" in p and "limit 0.05 mm" in p for p in out)


def test_component_yaml_float_noise_passes_and_a_changed_string_fails():
    base = yaml.safe_dump({"kind": "element", "summary": "a gauge", "triangles": 120, "size_mm": [10.0, 20.5, 3.0],
                           "files": ["component.yaml", "a.glb"]})
    noisy = yaml.safe_dump({"kind": "element", "summary": "a gauge", "triangles": 120, "size_mm": [10.0 + 1e-3, 20.5, 3.0 - 1e-3],
                            "files": ["component.yaml", "a.glb"]})
    assert drift.yaml_problems(base, noisy) == []
    moved = yaml.safe_dump({"kind": "element", "summary": "a gauge", "triangles": 120, "size_mm": [10.5, 20.5, 3.0],
                            "files": ["component.yaml", "a.glb"]})
    out = drift.yaml_problems(base, moved)
    assert len(out) == 1 and "size_mm[0] differs by 0.5, limit 0.05" in out[0]
    assert any("summary" in p for p in drift.yaml_problems(base, base.replace("a gauge", "a dial")))
    assert any("triangles" in p for p in drift.yaml_problems(base, base.replace("120", "121")))
    assert any("files" in p for p in drift.yaml_problems(base, base.replace("a.glb", "b.glb")))
    assert any("extra" in p for p in drift.yaml_problems(base, base + "extra: 1\n"))


def perturb(path, delta):
    path.write_bytes(nudged(path.read_bytes(), "POSITION", delta))


def test_promote_leaves_a_within_tolerance_file_alone_and_overwrites_a_real_difference(tree):
    scenes, models = tree
    assert build.run("build", scenes, models)["ok"]
    glb = models / "kit" / "plate" / "plate.glb"
    original = glb.read_bytes()
    perturb(glb, drift.POSITION_TOL_M / 2)
    noisy = glb.read_bytes()
    assert noisy != original
    out = build.run("build", scenes, models)
    assert out["ok"] and out["changed"] == [] and glb.read_bytes() == noisy, "within tolerance: not rewritten"
    assert build.run("verify", scenes, models)["ok"]
    perturb(glb, 0.01)
    out = build.run("verify", scenes, models)
    assert not out["ok"] and any("kit/plate/plate.glb" in p and "surface differs" in p for p in out["problems"])
    out = build.run("build", scenes, models)
    assert out["changed"] == ["kit/plate/plate.glb"] and glb.read_bytes() == original


# --- the surface compare (#2044) ---------------------------------------------------------------------------------

def surface_glb(pos, tris, role="trim_black", mesh="Part", joints=None, weights=None, joint_names=None, extra=()):
    """A GLB with one (or more) hand-made primitives. `extra` are more (pos, tris, role) primitives of the same mesh."""
    blob = bytearray()
    views, accs = [], []

    def add(arr, ctype, typ, target):
        while len(blob) % 4:
            blob.append(0)
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": arr.nbytes, "target": target})
        blob.extend(arr.tobytes())
        acc = {"bufferView": len(views) - 1, "componentType": ctype, "count": len(arr), "type": typ}
        if typ == "VEC3" and ctype == 5126:
            acc["min"], acc["max"] = arr.min(0).tolist(), arr.max(0).tolist()
        accs.append(acc)
        return len(accs) - 1

    prims, materials = [], []
    for k, (pp, tt, rr) in enumerate([(pos, tris, role), *extra]):
        pp = np.asarray(pp, np.float32)
        attrs = {"POSITION": add(pp, 5126, "VEC3", 34962)}
        if k == 0 and joints is not None:
            attrs["JOINTS_0"] = add(np.asarray(joints, np.uint16), 5123, "VEC4", 34962)
            attrs["WEIGHTS_0"] = add(np.asarray(weights, np.float32), 5126, "VEC4", 34962)
        idx = add(np.asarray(tt, np.uint32).reshape(-1), 5125, "SCALAR", 34963)
        materials.append({"name": rr})
        prims.append({"attributes": attrs, "indices": idx, "material": k})
    doc = {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0]}],
           "nodes": [{"name": "N", "mesh": 0}], "meshes": [{"name": mesh, "primitives": prims}],
           "materials": materials, "accessors": accs, "bufferViews": views, "buffers": [{"byteLength": len(blob)}]}
    if joint_names:
        doc["nodes"][0]["skin"] = 0
        doc["nodes"][0]["children"] = list(range(1, 1 + len(joint_names)))
        for n in joint_names:
            doc["nodes"].append({"name": n})
        doc["skins"] = [{"joints": list(range(1, 1 + len(joint_names)))}]
    return pack(doc, blob)


def grid(n=8, size=0.2):
    """A flat n x n grid of quads (two triangles each) in the xy plane, `size` metres across."""
    xs = np.linspace(0, size, n + 1)
    pos = np.array([[x, y, 0.0] for y in xs for x in xs])
    tris = []
    for j in range(n):
        for i in range(n):
            a = j * (n + 1) + i
            tris += [[a, a + 1, a + n + 2], [a, a + n + 2, a + n + 1]]
    return pos, np.array(tris)


def test_permuted_vertices_compare_equal():
    pos, tris = grid()
    perm = np.random.default_rng(1).permutation(len(pos))          # new vertex i is old vertex perm[i]
    inv = np.argsort(perm)
    a = surface_glb(pos, tris)
    b = surface_glb(pos[perm], inv[tris])
    assert a != b and drift.glb_problems(a, b) == []


def test_a_quad_split_along_the_other_diagonal_compares_equal():
    pos = np.array([[0, 0, 0], [0.1, 0, 0], [0.1, 0.1, 0], [0, 0.1, 0]], float)
    a = surface_glb(pos, [[0, 1, 2], [0, 2, 3]])
    b = surface_glb(pos, [[0, 1, 3], [1, 2, 3]])
    assert a != b and drift.glb_problems(a, b) == []


def test_a_vertex_moved_past_tolerance_names_the_mesh():
    pos, tris = grid()
    moved = pos.copy()
    moved[40, 2] += 0.002                                           # an interior vertex, 2 mm out of the plane
    out = drift.glb_problems(surface_glb(pos, tris), surface_glb(moved, tris))
    assert out and all("mesh Part primitive 0 (trim_black)" in p for p in out)
    assert any("surface differs" in p for p in out)
    tiny = pos.copy()
    tiny[40, 2] += 2e-5
    assert drift.glb_problems(surface_glb(pos, tris), surface_glb(tiny, tris)) == []


def test_a_missing_part_is_reported():
    pos, tris = grid()
    part = (pos + [0, 0, 0.1], tris, "trim_black")
    both = surface_glb(pos, tris, extra=[part])
    out = drift.glb_problems(both, surface_glb(pos, tris))
    assert any("mesh Part" in p and "primitives" in p and "count differs (2 committed, 1 rebuilt)" in p for p in out)
    # and a part that is there but half as large
    small = (pos[:, :] * 0.5 + [0, 0, 0.1], tris, "trim_black")
    out = drift.glb_problems(both, surface_glb(pos, tris, extra=[small]))
    assert any("mesh Part primitive 1" in p and ("area" in p or "bounding box" in p or "surface differs" in p) for p in out)


def test_a_changed_palette_role_is_reported():
    pos, tris = grid()
    out = drift.glb_problems(surface_glb(pos, tris, role="trim_black"), surface_glb(pos, tris, role="hull_red"))
    assert any("hull_red" in p for p in out)
    assert any("mesh Part" in p or "mesh" in p for p in out) or any("materials" in p for p in out)


def skinned(perm=None, other_joint=False, names=("Root", "Arm")):
    pos, tris = grid(6)
    n = len(pos)
    w = np.clip(pos[:, 0] / 0.2, 0, 1).astype(np.float32)          # blend from Root to Arm across x
    joints = np.zeros((n, 4), np.uint16)
    joints[:, 1] = 1
    weights = np.zeros((n, 4), np.float32)
    weights[:, 0], weights[:, 1] = 1 - w, w
    if other_joint:
        joints[:, 1] = 2                                            # the Arm share moves to a third joint
    if perm is not None:
        inv = np.argsort(perm)
        pos, tris, joints, weights = pos[perm], inv[tris], joints[perm], weights[perm]
    return surface_glb(pos, tris, mesh="Body", joints=joints, weights=weights, joint_names=list(names) + ["Hand"])


def test_a_skinned_mesh_with_permuted_vertices_compares_equal():
    perm = np.random.default_rng(2).permutation(49)
    assert skinned() != skinned(perm) and drift.glb_problems(skinned(), skinned(perm)) == []


def test_weights_moved_to_another_joint_are_reported():
    out = drift.glb_problems(skinned(), skinned(other_joint=True))
    assert any("mesh Body" in p and "skin weights" in p for p in out)


def test_a_changed_joint_name_in_a_skinned_mesh_is_reported():
    out = drift.glb_problems(skinned(), skinned(names=("Root", "Elbow")))
    assert any("Arm" in p and "Elbow" in p for p in out)
