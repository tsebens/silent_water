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


def pieces(m):
    """Connected pieces of the mesh, by shared vertices."""
    parent = list(range(len(m.verts)))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for a, b, c in m.tris:
        parent[find(a)] = find(b)
        parent[find(b)] = find(c)
    return len({find(i) for i in np.unique(m.tris)})


def test_rocks_wind_outward_and_hulls_contain_them():
    for cls in ("boulders", "outcrops", "monoliths"):
        for v in range(4):
            r = rockgen.make_rock(cls, v, 2)
            for m in (r.visual, r.convcol):
                p = m.verts[m.tris]
                assert float(np.einsum("ij,ij->i", p[:, 0], np.cross(p[:, 1], p[:, 2])).sum()) > 0      # positive volume
            h = r.convcol
            fn = np.cross(h.verts[h.tris[:, 1]] - h.verts[h.tris[:, 0]], h.verts[h.tris[:, 2]] - h.verts[h.tris[:, 0]])
            fn /= np.linalg.norm(fn, axis=1)[:, None]
            off = np.einsum("ij,ij->i", fn, h.verts[h.tris[:, 0]])
            assert float((r.visual.verts @ fn.T - off).max()) < 1e-6                                 # no vertex outside
            assert float((h.verts @ fn.T - off).max()) < 1e-6                                        # and it is convex


def test_wear_sits_on_edges_and_face_middles_are_clean():
    r = rockgen.make_rock("boulders", 0, 1)
    wear = r.visual.colors[:, 0]
    assert 0.2 < float((wear > 0.3).mean()) < 0.8
    assert float((wear == 0).mean()) > 0.15
    stacked = rockgen.make_rock("outcrops", 0, 1)
    assert float(stacked.visual.colors[:, 1].max()) > 0.5          # blocks overlap, so some vertices sit in a crevice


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
    # Euler: each closed sphere-like piece (a block, or a gravel stone) has V - E + F = 2
    nverts, ntris = len(r.visual.verts), len(r.visual.tris)
    assert nverts - ntris * 3 // 2 + ntris == 2 * pieces(r.visual)
    if r.convcol:
        closed_components(r.convcol)
        assert pieces(r.convcol) == 1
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
def test_glb_is_smooth_and_carries_convexity_colours(cls, tmp_path):
    r = rockgen.make_rock(cls, 0, 1)
    path = tmp_path / "r.glb"
    rockgen.write_glb(r, path)
    doc, binary = parse_glb(path)
    for mesh in doc["meshes"]:
        want = {"POSITION", "NORMAL"} | ({"COLOR_0"} if not mesh["name"].endswith("-convcol") else set())
        for prim in mesh["primitives"]:
            assert set(prim["attributes"]) == want
    acc = doc["accessors"][doc["meshes"][0]["primitives"][0]["attributes"]["POSITION"]]
    assert acc["count"] == len(r.visual.verts)                      # shared vertices, not three per triangle
    assert len(r.visual.verts) < len(r.visual.tris) * 3 / 2
    n = rockgen.vertex_normals(r.visual)
    assert np.allclose(np.linalg.norm(n, axis=1), 1.0, atol=1e-5)
    # neighbouring vertex normals are similar: smooth, not faceted
    t = r.visual.tris
    # gravel stones are a few plain facets each, so their shared normals turn further between neighbours
    assert float(np.mean(np.sum(n[t[:, 0]] * n[t[:, 1]], axis=1))) > (0.3 if cls == "gravel" else 0.6)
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


# --- convexity data (arc #1879) ---------------------------------------------------------------------------------

def _blob(cube: bool) -> rockgen.Mesh:
    dirs, faces = rockgen.icosphere(3)
    pts = dirs / np.abs(dirs).max(axis=1)[:, None] if cube else dirs
    return rockgen.Mesh(pts.copy(), faces, ["floor_rock"] * len(faces))


def test_cube_corners_have_high_edge_wear_and_a_sphere_is_near_zero():
    cube, sphere = _blob(True), _blob(False)
    wear = rockgen.convexity_colors(cube, 0.5)[:, 0]
    corners = np.abs(cube.verts).sum(axis=1) > 2.4              # the icosphere has no vertex exactly at a corner
    assert corners.sum() >= 8 and float(wear[corners].max()) > 0.5 and float(wear[corners].mean()) > 0.3
    flat_faces = np.sum(np.isclose(np.abs(cube.verts), 1.0), axis=1) == 1
    assert float(np.median(wear[flat_faces])) < 0.05
    sph = rockgen.convexity_colors(sphere, 0.5)
    assert float(sph[:, 0].max()) < 0.05 and float(sph[:, 1].max()) < 0.05


def test_a_dent_reads_as_crevice():
    m = _blob(False)
    v = m.verts.copy()
    v *= (1 - 0.25 * np.exp(-8 * np.sum((v - [0, 1, 0]) ** 2, axis=1)))[:, None]
    c = rockgen.convexity_colors(rockgen.Mesh(v, m.tris, m.roles), 0.5)
    assert float(c[:, 1].max()) > 0.3


@pytest.mark.parametrize("cls", CLASSES)
def test_colours_are_deterministic_ranged_and_visual_only(cls):
    a, b = rockgen.make_rock(cls, 2, 5), rockgen.make_rock(cls, 2, 5)
    assert a.visual.colors is not None and a.visual.colors.shape == (len(a.visual.verts), 4)
    assert np.array_equal(a.visual.colors, b.visual.colors)
    assert a.visual.colors.min() >= 0.0 and a.visual.colors.max() <= 1.0
    assert len(np.unique(a.visual.colors[:, 2])) == 1                        # one seed value per rock
    assert rockgen.make_rock(cls, 3, 5).visual.colors[0, 2] != a.visual.colors[0, 2]
    if a.convcol is not None:
        assert a.convcol.colors is None


@pytest.mark.parametrize("cls", CLASSES)
def test_colours_leave_geometry_untouched(cls, tmp_path):
    r = rockgen.make_rock(cls, 1, 0)
    with_c, without = tmp_path / "c.glb", tmp_path / "n.glb"
    rockgen.write_glb(r, with_c)
    r.visual.colors = None
    rockgen.write_glb(r, without)
    dc, bc = parse_glb(with_c)
    dn, bn = parse_glb(without)

    def attr(doc, binary, name):
        prim = doc["meshes"][0]["primitives"][0]
        acc = doc["accessors"][prim["attributes"][name]]
        view = doc["bufferViews"][acc["bufferView"]]
        return binary[view["byteOffset"]:view["byteOffset"] + view["byteLength"]]

    for name in ("POSITION", "NORMAL"):
        assert attr(dc, bc, name) == attr(dn, bn, name)
    assert len(dc["meshes"][0]["primitives"]) == len(dn["meshes"][0]["primitives"])


def test_crack_cell_is_per_rock_and_scales_with_class():
    from profiles import CRACK_SCALE_M
    assert float(rockgen.make_rock("gravel", 0, 0).visual.colors[:, 3].max()) == 0.0         # gravel has no cracks
    cells = {}
    for cls in ("cobbles", "boulders", "outcrops"):
        a = rockgen.make_rock(cls, 0, 0).visual.colors[:, 3]
        assert len(np.unique(a)) == 1 and 0.0 < float(a[0]) <= 1.0
        cells[cls] = float(a[0]) * CRACK_SCALE_M
    assert cells["cobbles"] < cells["boulders"] < cells["outcrops"]
