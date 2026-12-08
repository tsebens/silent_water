"""The selection of slow tests from a changed-path list: a pure function."""
from pathlib import Path

import pytest

from tests import selection

USES = {"plate": [], "knob": ["plate"], "panel": ["knob"], "other": []}


def chosen(paths):
    ch = selection.changed_slugs(paths)
    return selection.with_dependents(ch, USES)


def test_a_scene_script_change_selects_that_scene():
    assert chosen(["tools/cadkit/scenes/other.py"]) == {"other"}


def test_a_generated_file_change_selects_its_scene():
    assert chosen(["assets/models/kit/other/other.glb"]) == {"other"}
    assert chosen(["assets/models/kit/other/component.yaml"]) == {"other"}


def test_a_dependent_scene_is_selected_transitively():
    assert chosen(["tools/cadkit/scenes/plate.py"]) == {"plate", "knob", "panel"}


def test_a_library_change_selects_everything():
    assert selection.selects_everything(["tools/cadkit/cadkit/build.py"])
    assert selection.selects_everything(["tools/cadkit/tests/conftest.py"])
    assert not selection.selects_everything(["tools/cadkit/scenes/plate.py"])


def test_an_empty_list_selects_no_slow_test():
    assert selection.changed_slugs([]) == set()
    assert not selection.slow_test_selected({"plate"}, set())
    assert not selection.slow_test_selected({selection.ALL}, set())


def test_a_slow_test_runs_only_for_its_scenes_unless_it_covers_any():
    assert selection.slow_test_selected({"knob"}, {"plate", "knob"})
    assert not selection.slow_test_selected({"other"}, {"plate", "knob"})
    assert selection.slow_test_selected({selection.ALL}, {"plate"})
    assert selection.slow_test_selected({"other"}, selection.ALL)


def test_uses_are_read_from_the_scripts_without_importing(tmp_path):
    (tmp_path / "a.py").write_text("USES: list[str] = []\n")
    (tmp_path / "b.py").write_text('SLUG = "b"\nUSES = ["a"]\n')
    assert selection.uses_of(tmp_path) == {"a": [], "b": ["a"]}
    assert selection.selected_scenes(["tools/cadkit/scenes/a.py"], tmp_path) == {"a", "b"}
    assert selection.selected_scenes(["tools/cadkit/cadkit/x.py"], tmp_path) == selection.ALL
    assert selection.selected_scenes([], tmp_path) == set()


def test_a_folder_cadkit_does_not_build_selects_nothing(tmp_path):
    (tmp_path / "a.py").write_text("USES: list[str] = []\n")
    assert selection.selected_scenes(["assets/models/equipment/not_a_scene/not_a_scene.glb"], tmp_path) == set()
    assert selection.selected_scenes(["assets/models/kit/a/a.glb"], tmp_path) == {"a"}
