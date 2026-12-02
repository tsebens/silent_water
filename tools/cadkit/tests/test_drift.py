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
    assert len(out) == 1 and "positions differ by up to 3.2 mm" in out[0] and "limit 0.05 mm" in out[0]
    assert "mesh" in out[0] or "meshes" in out[0]


def test_normals_beyond_tolerance_are_reported(glb):
    out = drift.glb_problems(glb, nudged(glb, "NORMAL", 0.01))
    assert any("NORMAL" in p and "limit 0.001" in p for p in out)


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
    assert any("vertex count differs" in p or "index count differs" in p for p in out)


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
    assert not out["ok"] and any("kit/plate/plate.glb" in p and "positions differ" in p for p in out["problems"])
    out = build.run("build", scenes, models)
    assert out["changed"] == ["kit/plate/plate.glb"] and glb.read_bytes() == original
