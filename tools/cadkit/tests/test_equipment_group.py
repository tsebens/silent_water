"""The equipment group: builds, checks and verifies like any group, with a 15,000 triangle budget and no mount checks."""
import textwrap

from cadkit import build, library

SCENE = '''
from cadkit.library import out_dir, write_entry
from cadkit.solids import Solid, box, export_solids_glb

SLUG, GROUP = "tiny_tool", "equipment"
USES: list[str] = []


def build() -> dict:
    rep = export_solids_glb([Solid(box(40, 100, 40), "trim_black")], out_dir(GROUP, SLUG) / "tiny_tool.glb", "N")
    write_entry(GROUP, SLUG, {"kind": "element", "summary": "test", "tags": [], "triangles": rep["triangles"]})
    return {"slug": SLUG, "triangles": rep["triangles"]}
'''


def _tree(tmp_path):
    scenes, models = tmp_path / "scenes", tmp_path / "models"
    scenes.mkdir()
    models.mkdir()
    (scenes / "tiny_tool.py").write_text(textwrap.dedent(SCENE))
    return scenes, models


def test_group_and_budget():
    assert "equipment" in library.GROUPS
    assert library.TRIANGLE_BUDGET["equipment"] == 15000


def test_an_equipment_scene_builds_checks_and_verifies(tmp_path):
    scenes, models = _tree(tmp_path)
    assert build.run("check", scenes, models)["ok"]
    assert build.run("build", scenes, models)["ok"]
    assert (models / "equipment" / "tiny_tool" / "tiny_tool.glb").is_file()
    assert build.run("verify", scenes, models)["ok"]


def test_an_equipment_scene_passes_under_and_fails_over_the_budget(tmp_path, monkeypatch):
    scenes, models = _tree(tmp_path)
    monkeypatch.setitem(library.TRIANGLE_BUDGET, "equipment", 12)      # a box is 12 triangles
    assert build.run("build", scenes, models)["ok"]
    monkeypatch.setitem(library.TRIANGLE_BUDGET, "equipment", 11)
    out = build.run("build", scenes, models)
    assert not out["ok"] and "the budget for equipment is 11" in out["error"]


def test_mounts_are_not_checked_for_equipment(monkeypatch):
    monkeypatch.setattr(build.mount, "problems", lambda *a: ["should not be called"])
    build._check_mounts("tiny_tool", "equipment")
