import numpy as np
import pytest

from cadkit import library
from cadkit.solids import (GeometryError, Solid, at, box, expect, expect_in_front, export_solids_glb, prism, read_glb,
                           srgb_to_linear)


@pytest.fixture
def staging(tmp_path):
    library.set_root(tmp_path)
    library.take_written()
    yield tmp_path
    library.set_root(library.MODELS)
    library.take_written()


def test_roles_come_from_the_godot_palette():
    roles = library.roles()
    sw = library.swatches()
    assert "control_interface" in roles and roles["control_interface"]["swatch"] == "sub_orange"
    assert sw["sub_orange"] == pytest.approx((1.0, 0x90 / 255, 0x40 / 255), abs=1e-6)
    for name, r in roles.items():
        for field in ("swatch", "glow", "stripe"):
            assert not r[field] or r[field] in sw, f"{name}.{field} names a swatch that does not exist"


def test_a_glb_has_one_surface_per_role_named_by_the_role(staging):
    path = staging / "kit" / "thing" / "thing.glb"
    solids = [Solid(box(100, 50, 20), "control_interface"), Solid(at(box(10, 10, 10), x=80), "trim_black"),
              Solid(at(box(10, 10, 10), x=-80), "control_interface")]
    rep = export_solids_glb(solids, path, "Thing")
    assert rep["triangles"] == 36
    assert rep["glb"] == "res://assets/models/kit/thing/thing.glb"
    glb = read_glb(path)
    assert glb["surfaces"] == {"control_interface": 24, "trim_black": 12}, "solids of one role share a surface"
    assert np.allclose(glb["bounds"], [[-0.085, -0.025, 0.0], [0.085, 0.025, 0.02]], atol=1e-6)
    assert (staging / "kit" / "thing" / "thing.glb.import").read_text().count("vertex_color_import.gd") == 1
    assert library.take_written() == [path]


def test_the_preview_colour_is_linear_and_a_glowing_role_shows_its_glow(staging):
    import json, struct
    path = staging / "kit" / "ink" / "ink.glb"
    export_solids_glb([Solid(box(10, 10, 10), "readout_ink")], path, "Ink")
    data = path.read_bytes()
    doc = json.loads(data[20:20 + struct.unpack_from("<I", data, 12)[0]])
    want = srgb_to_linear(library.swatches()["light_readout"])
    assert doc["materials"][0]["name"] == "readout_ink"
    assert doc["materials"][0]["pbrMetallicRoughness"]["baseColorFactor"][:3] == pytest.approx(want, abs=1e-5)


def test_an_unknown_role_is_refused(staging):
    with pytest.raises(ValueError, match="not a palette role"):
        export_solids_glb([Solid(box(10, 10, 10), "brass")], staging / "kit" / "x" / "x.glb", "X")


def test_prisms_stay_low_poly_at_any_tolerance(staging):
    a = export_solids_glb([Solid(prism(12, 20, 30), "trim_black")], staging / "kit" / "a" / "a.glb", "A", tol_mm=0.01, ang=0.05)
    b = export_solids_glb([Solid(prism(12, 20, 30), "trim_black")], staging / "kit" / "b" / "b.glb", "B", tol_mm=1.0, ang=1.0)
    assert a["triangles"] == b["triangles"] == 44


def test_expect_and_expect_in_front():
    expect(True, "fine")
    with pytest.raises(GeometryError, match="knob clears the guard"):
        expect(False, "knob clears the guard")
    expect_in_front([Solid(box(10, 10, 10), "trim_black")], "part")
    with pytest.raises(GeometryError, match="behind the mount face"):
        expect_in_front([Solid(at(box(10, 10, 10), z=-3), "trim_black")], "part")


# --- smooth shading ---------------------------------------------------------------------------------------------

def _smooth(shape, role="trim_black", **kw):
    from cadkit.solids import surfaces
    (_, pos, nrm), = surfaces([Solid(shape, role, shading="smooth", **kw)])
    return pos, nrm


def test_a_smooth_sphere_has_radial_normals():
    import build123d as bd
    from cadkit.solids import surfaces
    (_, pos, nrm), = surfaces([Solid(bd.Solid.make_sphere(20.0), "trim_black", shading="smooth")],
                              smooth_tol_mm=0.05, smooth_ang=0.3)
    radial = pos / np.linalg.norm(pos, axis=1, keepdims=True)
    assert (nrm * radial).sum(axis=1).min() > 0.99          # within 8 degrees of radial at every corner
    assert np.abs(np.linalg.norm(nrm, axis=1) - 1).max() < 1e-4


def test_a_cube_with_a_40_degree_crease_keeps_hard_edges():
    from cadkit.solids import surfaces
    solid = Solid(box(10, 10, 10), "trim_black", shading="smooth", crease_deg=40.0)
    (_, pos, nrm), = surfaces([solid])
    (_, _, flat), = surfaces([Solid(box(10, 10, 10), "trim_black")])
    assert np.allclose(nrm, flat, atol=1e-5)


def test_a_coarse_cylinder_is_smooth_on_the_flanks_and_hard_on_the_rims():
    shape = prism(16, 10, 30)                                # 22.5 degrees between flank faces: inside the crease
    pos, nrm = _smooth(shape)
    flank = np.abs(nrm[:, 2]) < 1e-3
    rim = np.abs(nrm[:, 2]) > 0.999
    assert flank.any() and rim.any() and (flank | rim).all()   # no corner leans between rim and flank
    assert np.allclose(np.abs(nrm[rim][:, 2]), 1.0, atol=1e-4)
    side = pos[flank]
    radial = side[:, :2] / np.linalg.norm(side[:, :2], axis=1, keepdims=True)
    assert (nrm[flank][:, :2] * radial).sum(axis=1).min() > 0.98   # the flank normals follow the radius
    assert len({tuple(n.round(3)) for n in nrm[flank]}) > 16       # a normal per corner, not per face


def test_a_chamfered_box_blends_the_chamfer_only_within_the_crease():
    from cadkit.solids import surfaces
    shape = box(20, 20, 20, chamfer_mm=1.0)                  # chamfer faces are 45 degrees from their neighbours
    (_, _, flat), = surfaces([Solid(shape, "trim_black")])
    _, hard = _smooth(shape, crease_deg=30.0)                # sharper than the crease: every corner keeps its face
    _, soft = _smooth(shape, crease_deg=50.0)                # within the crease: the corners blend
    assert np.allclose(hard, flat, atol=1e-5)
    assert np.abs(soft - flat).max() > 0.1


def test_smooth_tolerance_applies_only_to_smooth_solids():
    from cadkit.solids import surfaces
    cyl = prism(24, 10, 30)
    flat = surfaces([Solid(cyl, "trim_black")], smooth_tol_mm=5.0, smooth_ang=1.5)
    smooth = surfaces([Solid(cyl, "trim_black", shading="smooth")], smooth_tol_mm=5.0, smooth_ang=1.5)
    base = surfaces([Solid(cyl, "trim_black")])
    assert np.array_equal(flat[0][1], base[0][1]) and np.array_equal(flat[0][2], base[0][2])
    assert len(smooth[0][1]) <= len(base[0][1])


def test_a_scene_with_no_smooth_solid_writes_the_same_bytes(staging):
    from cadkit.solids import surfaces, write_glb
    solids = [Solid(box(100, 50, 20), "control_interface"), Solid(at(prism(12, 5, 8), x=80), "trim_black")]
    a, b = staging / "a.glb", staging / "b.glb"
    write_glb(a, "T", surfaces(solids))
    export_solids_glb(solids, b, "T", smooth_tol_mm=3.0, smooth_ang=1.0)
    assert a.read_bytes() == b.read_bytes()


def test_a_mixed_scene_keeps_flat_solids_flat(staging):
    from cadkit.solids import surfaces
    (_, _, mixed), = surfaces([Solid(box(10, 10, 10), "trim_black"),
                               Solid(at(prism(16, 5, 8), x=50), "trim_black", shading="smooth")])
    (_, _, flat), = surfaces([Solid(box(10, 10, 10), "trim_black")])
    assert np.array_equal(mixed[:len(flat)], flat)


def test_an_unknown_shading_is_refused():
    from cadkit.solids import surfaces
    with pytest.raises(ValueError):
        surfaces([Solid(box(10, 10, 10), "trim_black", shading="gouraud")])


def test_an_organic_glb_carries_its_rest_positions_as_texcoords(staging):
    solids = [Solid(box(100, 50, 20), "trim_black"), Solid(at(prism(12, 5, 8), x=80), "control_interface")]
    path = staging / "organics" / "fish" / "fish.glb"
    export_solids_glb(solids, path, "T")
    got = read_glb(path)
    from cadkit.solids import surfaces
    pos = np.concatenate([s[1] for s in surfaces(solids)])
    assert np.allclose(got["rest_coords"], pos, atol=1e-7)
    assert b"TEXCOORD_1" in path.read_bytes()


def test_a_non_organic_scene_is_written_byte_identical_to_before(staging):
    from cadkit.solids import surfaces, write_glb
    solids = [Solid(box(100, 50, 20), "control_interface"), Solid(at(prism(12, 5, 8), x=80), "trim_black")]
    before, after = staging / "before.glb", staging / "kit" / "x" / "x.glb"
    write_glb(before, "T", surfaces(solids))          # the writer as it was: no coordinates
    export_solids_glb(solids, after, "T")
    assert before.read_bytes() == after.read_bytes()
    assert "rest_coords" not in read_glb(after)
