"""The vehicles group: builds, checks and verifies like any group, with a 20,000 triangle budget and no mount checks."""
import textwrap

from cadkit import build, library

SCENE = '''
from cadkit.library import out_dir, write_entry
from cadkit.solids import Solid, box, export_solids_glb

SLUG, GROUP = "tiny_craft", "vehicles"
USES: list[str] = []


def build() -> dict:
    rep = export_solids_glb([Solid(box(40, 100, 40), "trim_black")], out_dir(GROUP, SLUG) / "tiny_craft.glb", "N")
    write_entry(GROUP, SLUG, {"kind": "element", "summary": "test", "tags": [], "triangles": rep["triangles"]})
    return {"slug": SLUG, "triangles": rep["triangles"]}
'''


def _tree(tmp_path):
    scenes, models = tmp_path / "scenes", tmp_path / "models"
    scenes.mkdir()
    models.mkdir()
    (scenes / "tiny_craft.py").write_text(textwrap.dedent(SCENE))
    return scenes, models


def test_group_and_budget():
    assert "vehicles" in library.GROUPS
    assert library.TRIANGLE_BUDGET["vehicles"] == 20000


def test_a_vehicles_scene_builds_checks_and_verifies(tmp_path):
    scenes, models = _tree(tmp_path)
    assert build.run("check", scenes, models)["ok"]
    assert build.run("build", scenes, models)["ok"]
    assert (models / "vehicles" / "tiny_craft" / "tiny_craft.glb").is_file()
    assert build.run("verify", scenes, models)["ok"]


def test_a_program_folder_without_component_yaml_is_ignored(tmp_path):
    scenes, models = _tree(tmp_path)
    (models / "vehicles" / "sub_interior").mkdir(parents=True)
    (models / "vehicles" / "sub_interior" / "program.yaml").write_text("hull: {}\n")
    assert build.run("build", scenes, models)["ok"]
    assert build.run("verify", scenes, models)["ok"]


def test_a_vehicles_scene_passes_under_and_fails_over_the_budget(tmp_path, monkeypatch):
    scenes, models = _tree(tmp_path)
    monkeypatch.setitem(library.TRIANGLE_BUDGET, "vehicles", 12)      # a box is 12 triangles
    assert build.run("build", scenes, models)["ok"]
    monkeypatch.setitem(library.TRIANGLE_BUDGET, "vehicles", 11)
    out = build.run("build", scenes, models)
    assert not out["ok"] and "the budget for vehicles is 11" in out["error"]


def test_mounts_are_not_checked_for_vehicles(monkeypatch):
    monkeypatch.setattr(build.mount, "problems", lambda *a: ["should not be called"])
    build._check_mounts("tiny_craft", "vehicles")
