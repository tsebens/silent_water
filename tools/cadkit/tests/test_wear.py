import struct
import json

import numpy as np
import pytest

from cadkit import library, wear
from cadkit.solids import Solid, at, box, export_solids_glb, surfaces, tessellate
import build123d as bd


def _corners(shape):
    v, t = tessellate(shape)
    return v[t].reshape(-1, 3)


def _field(shape, sources=None):
    return wear.Field(wear.convex_edges(wear._tris(_corners(shape))), sources)


def test_a_convex_box_edge_weighs_high_and_its_face_centre_low():
    f = _field(box(1000, 1000, 20))
    on_edge = np.array([[500.0, 0.0, 20.0]])            # the top face's +X edge midpoint, in mm
    assert f.weight(on_edge)[0] == pytest.approx(1.0)
    assert f.weight(np.array([[0.0, 0.0, 20.0]]))[0] < wear.LOW


def test_a_concave_edge_weighs_zero():
    l_shape = box(200, 100, 20) + at(box(200, 20, 80), y=-40)     # a wall standing on a slab: the inner corner is concave
    f = _field(l_shape)
    inner = np.array([[0.0, -30.0, 20.0]])                         # along the slab/wall joint, away from its ends
    assert f.edge_weight(inner)[0] == 0.0


def test_a_wear_source_raises_weight_within_its_radius_only():
    src = wear.sources_mm([box(20, 20, 20).moved(bd.Location((300, 0, 0)))])
    f = wear.Field(np.zeros((0, 2, 3)), src)
    assert f.weight(np.array([[300.0, 0.0, 10.0]]))[0] == 1.0
    assert 0.0 < f.weight(np.array([[300.0 + 10 + wear.SOURCE_RADIUS_MM / 2, 0.0, 10.0]]))[0] < 1.0
    assert f.weight(np.array([[300.0 + 10 + wear.SOURCE_RADIUS_MM + 1, 0.0, 10.0]]))[0] == 0.0


def test_the_band_width_is_a_stated_constant():
    assert wear.BAND_MM == 8.0
    f = _field(box(1000, 1000, 20))
    inside = f.edge_weight(np.array([[500.0 - wear.BAND_MM / 2, 0.0, 20.0]]))[0]
    outside = f.edge_weight(np.array([[500.0 - wear.BAND_MM - 1, 0.0, 20.0]]))[0]
    assert inside == pytest.approx(0.5) and outside == 0.0



def test_a_one_metre_face_stays_below_the_low_threshold_at_its_centre():
    pos, w = wear.apply(_corners(box(1000, 1000, 20)))
    tri, wt = pos.reshape(-1, 3, 3) * 1000.0, w.reshape(-1, 3)
    centre = np.array([0.0, 0.0, 20.0])
    found = False
    for v, ww in zip(tri, wt):
        if not np.allclose(v[:, 2], 20.0):
            continue
        m = np.array([v[1] - v[0], v[2] - v[0]]).T[:2]
        if abs(np.linalg.det(m)) < 1e-9:
            continue
        s, t = np.linalg.solve(m, (centre - v[0])[:2])
        if s >= -1e-9 and t >= -1e-9 and s + t <= 1 + 1e-9:
            found = True
            assert ww[0] * (1 - s - t) + ww[1] * s + ww[2] * t < wear.LOW
    assert found
    assert wt.max() == pytest.approx(1.0)


def test_the_band_stays_narrow_after_subdivision():
    pos, w = wear.apply(_corners(box(1000, 1000, 20)))
    p = pos.astype(float) * 1000.0
    far = np.abs(p[:, 0]) < 400
    assert (w[far & (np.abs(p[:, 1]) < 400) & (p[:, 2] > 19)] < wear.LOW).all()


def test_subdivision_is_watertight_in_area_and_deterministic():
    shape = box(300, 200, 40, chamfer_mm=0)
    c = _corners(shape)
    a, wa = wear.apply(c)
    b, wb = wear.apply(c)
    assert a.tobytes() == b.tobytes() and wa.tobytes() == wb.tobytes()
    def area(p):
        t = p.astype(float).reshape(-1, 3, 3)
        return np.linalg.norm(np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]), axis=1).sum() / 2
    assert area(a) == pytest.approx(area(c), rel=1e-5)
    assert len(a) > len(c)



def _color0(path):
    data = path.read_bytes()
    jlen = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:20 + jlen])
    return [p["attributes"].get("COLOR_0") for m in doc["meshes"] for p in m["primitives"]]


def test_only_a_scene_that_opts_in_writes_color_0(tmp_path):
    library.set_root(tmp_path)
    library.take_written()
    try:
        solids = [Solid(box(100, 50, 20), "control_interface"), Solid(at(box(10, 10, 10), x=80), "trim_black", wear_source=True)]
        export_solids_glb(solids, tmp_path / "a.glb", "a")
        export_solids_glb(solids, tmp_path / "b.glb", "b", wear=True)
    finally:
        library.set_root(library.MODELS)
        library.take_written()
    assert _color0(tmp_path / "a.glb") == [None, None]
    assert all(c is not None for c in _color0(tmp_path / "b.glb"))
    plain = surfaces(solids)
    worn = surfaces(solids, wear=True)
    assert all(len(s) == 3 for s in plain) and all(len(s) == 4 for s in worn)
    assert (tmp_path / "b.glb").stat().st_size > (tmp_path / "a.glb").stat().st_size
