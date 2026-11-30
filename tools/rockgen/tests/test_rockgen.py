import json
import struct
from collections import Counter

import numpy as np
import pytest

import rockgen
from profiles import FLAT_TOLERANCE, CONVCOL_BUDGET, PROFILES

CLASSES = sorted(PROFILES)
VARIANTS = range(6)


def parse_glb(path):
    data = path.read_bytes()
    jl = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:20 + jl])
    binary = data[20 + jl + 8:]
    return doc, binary


def closed_components(m):
    """Each connected piece must be a closed, consistently oriented manifold."""
    edges = Counter()
    for a, b, c in m.tris:
        for e in ((a, b), (b, c), (c, a)):
            edges[e] += 1
    assert all(n == 1 for n in edges.values()), "an edge is used twice in one direction"
    assert all(edges.get((b, a)) == 1 for a, b in edges), "an edge has no partner: the mesh has a hole"
    return True


def bound_size(cls, m):
    ext = m.verts.max(axis=0) - m.verts.min(axis=0)
    return float(max(ext[0], ext[2])) if cls == "gravel" else float(ext.max())


@pytest.mark.parametrize("cls", CLASSES)
def test_same_inputs_give_identical_bytes(cls, tmp_path):
    for v in (0, 3):
        a, b = tmp_path / "a.glb", tmp_path / "b.glb"
        rockgen.write_glb(rockgen.make_rock(cls, v, 7), a)
        rockgen.write_glb(rockgen.make_rock(cls, v, 7), b)
        assert a.read_bytes() == b.read_bytes()
    rockgen.write_glb(rockgen.make_rock(cls, 1, 7), a)
    rockgen.write_glb(rockgen.make_rock(cls, 2, 7), b)
    assert a.read_bytes() != b.read_bytes()


@pytest.mark.parametrize("cls", CLASSES)
@pytest.mark.parametrize("v", VARIANTS)
def test_closed_and_in_size_range(cls, v):
    p = PROFILES[cls]
    r = rockgen.make_rock(cls, v, 1)
    closed_components(r.visual)
    nverts = len(r.visual.verts)
    # Euler: each closed sphere-like piece has V - E + F = 2
    pieces = p.stones[0] and len(r.visual.tris) // (20 * 4 ** p.stone_level) or 1
    assert nverts - len(r.visual.tris) * 3 // 2 + len(r.visual.tris) == 2 * pieces
    size = bound_size(cls, r.visual)
    assert p.size_min - 1e-6 <= size <= p.size_max + 1e-6


@pytest.mark.parametrize("cls", CLASSES)
@pytest.mark.parametrize("v", VARIANTS)
def test_triangle_budget(cls, v):
    r = rockgen.make_rock(cls, v, 1)
    assert len(r.visual.tris) <= PROFILES[cls].budget
    if r.convcol:
        assert len(r.convcol.tris) <= CONVCOL_BUDGET


@pytest.mark.parametrize("cls", CLASSES)
@pytest.mark.parametrize("v", VARIANTS)
def test_base_is_flat_and_buried(cls, v):
    p = PROFILES[cls]
    r = rockgen.make_rock(cls, v, 1)
    meshes = [r.visual] + ([r.convcol] if r.convcol else [])
    for m in meshes:
        y = m.verts[:, 1]
        assert y.min() == pytest.approx(-p.burial, abs=FLAT_TOLERANCE)
        base = y[y < -p.burial + FLAT_TOLERANCE]
        assert len(base) >= 3
        assert np.ptp(base) <= FLAT_TOLERANCE


@pytest.mark.parametrize("cls", CLASSES)
def test_glb_is_smooth_and_uncoloured(cls, tmp_path):
    r = rockgen.make_rock(cls, 0, 1)
    path = tmp_path / "r.glb"
    rockgen.write_glb(r, path)
    doc, binary = parse_glb(path)
    for mesh in doc["meshes"]:
        for prim in mesh["primitives"]:
            assert "COLOR_0" not in prim["attributes"]
            assert set(prim["attributes"]) == {"POSITION", "NORMAL"}
    acc = doc["accessors"][doc["meshes"][0]["primitives"][0]["attributes"]["POSITION"]]
    assert acc["count"] == len(r.visual.verts)                      # shared vertices, not three per triangle
    assert len(r.visual.verts) < len(r.visual.tris) * 3 / 2
    n = rockgen.vertex_normals(r.visual)
    assert np.allclose(np.linalg.norm(n, axis=1), 1.0, atol=1e-5)
    # neighbouring vertex normals are similar: smooth, not faceted
    t = r.visual.tris
    assert float(np.mean(np.sum(n[t[:, 0]] * n[t[:, 1]], axis=1))) > 0.6
    assert all(m["name"].startswith("floor_rock") for m in doc["materials"])


@pytest.mark.parametrize("cls", CLASSES)
def test_convcol_node_only_for_boulders_outcrops_and_monoliths(cls, tmp_path):
    path = tmp_path / "r.glb"
    rockgen.write_glb(rockgen.make_rock(cls, 0, 1), path)
    doc, _ = parse_glb(path)
    names = [n["name"] for n in doc["nodes"]]
    has = any(n.endswith("-convcol") for n in names)
    assert has == (cls in ("boulders", "outcrops", "monoliths"))


def test_monoliths_sit_in_range_and_budget_for_every_library_variant():
    p = PROFILES["monoliths"]
    assert (p.size_min, p.size_max) == (6.0, 12.0)
    for v in range(10):
        r = rockgen.make_rock("monoliths", v, 0)
        assert p.size_min - 1e-6 <= bound_size("monoliths", r.visual) <= p.size_max + 1e-6
        assert len(r.visual.tris) <= p.budget
        assert r.convcol is not None and len(r.convcol.tris) <= CONVCOL_BUDGET
        assert r.burial > PROFILES["outcrops"].burial


def test_monoliths_are_deterministic_per_seed():
    a, b = rockgen.make_rock("monoliths", 2, 5), rockgen.make_rock("monoliths", 2, 5)
    assert np.array_equal(a.visual.verts, b.visual.verts)
    assert not np.array_equal(a.visual.verts, rockgen.make_rock("monoliths", 2, 6).visual.verts)
