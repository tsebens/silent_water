import pytest

from cadkit import bake, blender_bake, library
from cadkit.solids import Solid, box, export_solids_glb, read_glb, surfaces
import build123d as bd



def _role():
    return sorted(library.roles())[0]


def _mk():
    r = _role()
    return [Solid(box(200, 120, 30), r), Solid(bd.Cylinder(30, 40), r)]


@pytest.fixture(autouse=True)
def _no_blender(monkeypatch):
    """These tests are about the CAD stage; the Blender stage has its own tests (test_blender_bake.py)."""
    monkeypatch.setattr(blender_bake, "bake_maps", lambda *a, **k: [])


OK = {"target_triangles": 2000, "cap": 4000, "fillet_mm": 3}


def test_a_valid_option_parses_and_cap_defaults():
    assert bake.parse(OK) == bake.Bake(2000, 4000, 3.0)
    assert bake.parse({"target_triangles": 500, "fillet_mm": 1.5}).cap == bake.DEFAULT_CAP


@pytest.mark.parametrize("bad", [
    None, [], {}, {"target_triangles": 100}, {"fillet_mm": 1},
    {**OK, "extra": 1}, {**OK, "target_triangles": 0}, {**OK, "target_triangles": 10.5}, {**OK, "target_triangles": True},
    {**OK, "cap": -1}, {**OK, "cap": 100}, {**OK, "fillet_mm": 0}, {**OK, "fillet_mm": "3"}, {**OK, "fillet_mm": -2},
])
def test_an_invalid_option_is_refused(bad):
    with pytest.raises(ValueError):
        bake.parse(bad)


def test_the_game_mesh_comes_within_tolerance_of_the_target(tmp_path):
    hi, _ = bake.filleted(_mk(), 3.0)
    for target in (600, 2000):
        b = bake.Bake(target, 20000, 3.0)
        surfs, rep = bake.game_surfaces(hi, b)
        n = sum(len(s[1]) for s in surfs) // 3
        assert n == rep["triangles"] and n <= b.cap
        assert abs(n - target) <= target * bake.TOLERANCE


def test_a_target_the_shape_cannot_reach_is_refused():
    hi, _ = bake.filleted(_mk(), 3.0)
    with pytest.raises(ValueError):
        bake.game_surfaces(hi, bake.Bake(10_000_000, 20_000_000, 3.0))


def test_export_with_bake_writes_the_game_glb_and_keeps_the_high_poly_out_of_the_tree(tmp_path, monkeypatch):
    monkeypatch.setattr(bake, "WORK", tmp_path / "work")
    monkeypatch.setattr(library, "_root", tmp_path / "models")
    out = tmp_path / "models" / "scene" / "x.glb"
    rep = export_solids_glb(_mk(), out, "X", bake=OK)
    assert abs(rep["triangles"] - 2000) <= 2000 * bake.TOLERANCE
    assert rep["bake"]["target_triangles"] == 2000
    assert read_glb(out)
    assert (tmp_path / "work" / "scene" / "x_hi.glb").is_file()
    assert [p.name for p in out.parent.glob("*.glb")] == ["x.glb"]        # no high-poly beside the game mesh


def test_a_scene_without_bake_builds_as_before(tmp_path, monkeypatch):
    monkeypatch.setattr(library, "_root", tmp_path)
    a, b = tmp_path / "a.glb", tmp_path / "b.glb"
    export_solids_glb(_mk(), a, "X")
    export_solids_glb(_mk(), b, "X", bake=None)
    assert a.read_bytes() == b.read_bytes()


def test_bake_refuses_wear_and_the_default_work_folder_is_git_ignored():
    with pytest.raises(ValueError):
        export_solids_glb(_mk(), library.REPO / "never.glb", "X", wear=True, bake=OK)
    assert ".asset_work" in bake.WORK.parts
