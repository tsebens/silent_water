"""The build's contract, on a tiny fake tree: discovery from USES, all or nothing, stale files, verify."""
import textwrap

import pytest
import yaml

from cadkit import build

SCENE = '''
from cadkit.library import entry, out_dir, write_entry
from cadkit.solids import Solid, box, expect, export_solids_glb

SLUG, GROUP = "{slug}", "kit"
USES: list[str] = {uses}
WIDTH = {width}


def build() -> dict:
    limit = min([entry(u)["width"] for u in USES], default=1000)
    expect(WIDTH <= limit, f"{{SLUG}} ({{WIDTH}} mm) fits what it uses ({{limit}} mm)")
    rep = export_solids_glb([Solid(box(WIDTH, 10, 10), "trim_black")], out_dir(GROUP, SLUG) / "{glb}.glb", "N")
    write_entry(GROUP, SLUG, {{"kind": "element", "summary": "test", "tags": [], "width": WIDTH,
                                "triangles": rep["triangles"]}})
    return {{"slug": SLUG, "triangles": rep["triangles"]}}
'''


def write_scene(folder, slug, uses=(), width=50, glb=None):
    (folder / f"{slug}.py").write_text(textwrap.dedent(SCENE).format(slug=slug, uses=list(uses), width=width, glb=glb or slug))


@pytest.fixture
def tree(tmp_path):
    scenes, models = tmp_path / "scenes", tmp_path / "models"
    scenes.mkdir()
    models.mkdir()
    write_scene(scenes, "plate", width=100)
    write_scene(scenes, "knob", uses=["plate"], width=40)
    return scenes, models


def snapshot(models):
    return {p.relative_to(models).as_posix(): p.read_bytes() for p in sorted(models.rglob("*")) if p.is_file()}


def test_order_puts_a_scene_after_what_it_uses_with_no_list_anywhere(tree):
    scenes, _ = tree
    write_scene(scenes, "a_panel", uses=["knob"], width=30)
    assert build.order(build.discover(scenes)) == ["plate", "knob", "a_panel"]


def test_unknown_use_and_cycles_are_errors(tree):
    scenes, _ = tree
    write_scene(scenes, "lamp", uses=["nothing"])
    with pytest.raises(build.BuildFailed, match="no build script"):
        build.order(build.discover(scenes))
    write_scene(scenes, "lamp", uses=["knob"])
    write_scene(scenes, "plate", uses=["lamp"])
    with pytest.raises(build.BuildFailed, match="cycle"):
        build.order(build.discover(scenes))


def test_build_writes_the_tree_and_a_rebuild_changes_nothing(tree):
    scenes, models = tree
    out = build.run("build", scenes, models)
    assert out["ok"] and "kit/knob/knob.glb" in out["changed"]
    entry = yaml.safe_load((models / "kit" / "knob" / "component.yaml").read_text())
    assert entry["files"] == ["component.yaml", "knob.glb"] and entry["built_by"] == "tools/cadkit/scenes/knob.py"
    before = snapshot(models)
    again = build.run("build", scenes, models)
    assert again["ok"] and again["changed"] == [] and snapshot(models) == before


def test_check_writes_nothing(tree):
    scenes, models = tree
    assert build.run("check", scenes, models)["ok"]
    assert snapshot(models) == {}


def test_a_shared_part_that_breaks_its_user_is_never_written(tree):
    scenes, models = tree
    build.run("build", scenes, models)
    before = snapshot(models)
    write_scene(scenes, "plate", width=20)            # the knob (40 mm) no longer fits the plate
    out = build.run("build", scenes, models)
    assert not out["ok"] and out["failed"] == "knob" and "fits what it uses (20 mm)" in out["error"]
    assert snapshot(models) == before, "not even the plate, which passed its own checks"


def test_a_file_a_scene_stops_making_is_removed(tree):
    scenes, models = tree
    build.run("build", scenes, models)
    (models / "kit" / "knob" / "notes.md").write_text("hand-written, not generated")
    write_scene(scenes, "knob", uses=["plate"], width=40, glb="knob_v2")
    out = build.run("build", scenes, models)
    assert out["ok"]
    assert not (models / "kit" / "knob" / "knob.glb").exists() and (models / "kit" / "knob" / "knob_v2.glb").exists()
    assert (models / "kit" / "knob" / "notes.md").exists(), "files the build did not make are left alone"


def test_verify_reports_stale_and_hand_edited_files(tree):
    scenes, models = tree
    build.run("build", scenes, models)
    clean = build.run("verify", scenes, models)
    assert clean["ok"] and clean["problems"] == []
    entry = models / "kit" / "knob" / "component.yaml"
    entry.write_text(entry.read_text().replace("summary: test", "summary: edited by hand"))
    write_scene(scenes, "plate", width=90)            # the script changed but nobody rebuilt
    out = build.run("verify", scenes, models)
    assert not out["ok"]
    assert any("kit/knob/component.yaml" in p and "by hand" in p for p in out["problems"])
    assert any("kit/plate/plate.glb" in p for p in out["problems"])


def test_a_scene_over_its_groups_triangle_budget_fails(tree, monkeypatch):
    scenes, models = tree
    monkeypatch.setitem(build.library.TRIANGLE_BUDGET, "kit", 10)
    out = build.run("build", scenes, models)
    assert not out["ok"] and "12 triangles; the budget for kit is 10" in out["error"]
    assert snapshot(models) == {}


def test_verify_reports_a_scene_folder_with_no_build_script(tree):
    scenes, models = tree
    build.run("build", scenes, models)
    (scenes / "knob.py").unlink()
    out = build.run("verify", scenes, models)
    assert any("kit/knob/component.yaml: no build script" in p for p in out["problems"])


def test_a_scene_may_carry_its_own_approved_budget(tree, monkeypatch):
    import pytest
    scenes, models = tree
    monkeypatch.setitem(build.library.TRIANGLE_BUDGET, "kit", 10)
    entry = {"triangles": 12, "triangle_budget": 20}
    monkeypatch.setattr(build.library, "entry", lambda slug: entry)
    build._check_budget("knob", "kit")
    entry["triangles"] = 21
    with pytest.raises(build.BuildFailed):
        build._check_budget("knob", "kit")


STATION = '''
from cadkit import mount
from cadkit.library import out_dir, write_entry
from cadkit.solids import Solid, box, export_solids_glb

SLUG, GROUP, USES = "desk", "stations", ["gauge_like"]


def build() -> dict:
    rep = export_solids_glb([Solid(box(100, 100, 10), "trim_black")], out_dir(GROUP, SLUG) / "desk.glb", "N")
    body = {{"kind": "station", "summary": "t", "tags": [], "triangles": rep["triangles"]}}
    {mounts}
    write_entry(GROUP, SLUG, body)
    return {{}}
'''
GAUGE_LIKE = SCENE.replace('"kind": "element"', '"kind": "element", "depth_mm": {{"behind_origin": 20.0, "in_front_of_origin": 15.0}}')


def station_tree(tmp_path, mounts):
    scenes, models = tmp_path / "scenes", tmp_path / "models"
    scenes.mkdir(parents=True)
    models.mkdir(parents=True)
    (scenes / "gauge_like.py").write_text(textwrap.dedent(GAUGE_LIKE).format(slug="gauge_like", uses=[], width=50, glb="g"))
    (scenes / "desk.py").write_text(textwrap.dedent(STATION).format(mounts=mounts))
    return scenes, models


def test_a_station_whose_instrument_back_is_coplanar_with_its_panel_fails_verify(tmp_path):
    scenes, models = station_tree(tmp_path, 'body["mounts"] = [mount.record("Gauge", "gauge_like", 20.0, "panel")]')
    out = build.run("verify", scenes, models)
    assert not out["ok"] and out["failed"] == "desk"
    assert "desk" in out["error"] and "Gauge" in out["error"] and "behind 20.0 mm" in out["error"]
    near = station_tree(tmp_path / "n", 'body["mounts"] = [mount.record("Gauge", "gauge_like", 20.4)]')   # 0.4 mm: still coplanar
    assert not build.run("verify", *near)["ok"]


def test_a_gapped_station_and_an_unconverted_one_pass_verify(tmp_path):
    from cadkit import mount
    scenes, models = station_tree(tmp_path, 'body["mounts"] = [mount.record("Gauge", "gauge_like", mount.stand_off(20.0))]')
    assert mount.MOUNT_GAP_MM > mount.COPLANAR_TOL_MM
    assert build.run("build", scenes, models)["ok"] and build.run("verify", scenes, models)["ok"]
    other = station_tree(tmp_path / "o", "pass")      # declares no mounts: not opted in, so not checked
    assert build.run("build", *other)["ok"] and build.run("verify", *other)["ok"]


def test_organics_get_rest_coords_and_other_groups_do_not(tmp_path):
    import textwrap
    from cadkit.solids import read_glb
    src = '''
from cadkit.library import out_dir, write_entry
from cadkit.solids import Solid, box, export_solids_glb
SLUG, GROUP = "{slug}", "{group}"
USES: list[str] = []
def build() -> dict:
    rep = export_solids_glb([Solid(box(40, 10, 100), "trim_black")], out_dir(GROUP, SLUG) / "{slug}.glb", "N")
    write_entry(GROUP, SLUG, {{"kind": "element", "summary": "t", "tags": [], "triangles": rep["triangles"]}})
    return {{"slug": SLUG}}
'''
    scenes, models = tmp_path / "scenes", tmp_path / "models"
    scenes.mkdir()
    models.mkdir()
    (scenes / "a_fish.py").write_text(textwrap.dedent(src.format(slug="a_fish", group="organics")))
    (scenes / "a_knob.py").write_text(textwrap.dedent(src.format(slug="a_knob", group="kit")))
    assert build.run("build", scenes, models)["ok"]
    assert "rest_coords" in read_glb(models / "organics" / "a_fish" / "a_fish.glb")
    assert "rest_coords" not in read_glb(models / "kit" / "a_knob" / "a_knob.glb")


# --- scoped runs -----------------------------------------------------------------------------------------------

@pytest.fixture
def scoped(tree):
    """plate <- knob <- panel; panel also uses `rail` (outside plate's graph); `other` is unrelated; `base` is used by `knob2`."""
    scenes, models = tree
    write_scene(scenes, "rail", width=200)
    write_scene(scenes, "panel", uses=["knob", "rail"], width=30)
    write_scene(scenes, "other", width=10)
    return scenes, models


def test_scope_is_named_then_users_then_dependencies(scoped):
    scenes, _ = scoped
    write_scene(scenes, "base", width=300)
    write_scene(scenes, "knob2", uses=["base", "plate"], width=20)
    got = build.scope(build.discover(scenes), ["plate"])
    assert got == {"plate": "named", "knob": "user", "knob2": "user", "panel": "user", "base": "dependency", "rail": "dependency"}
    assert list(got) == [s for s in build.order(build.discover(scenes)) if s in got]
    assert build.scope(build.discover(scenes), ["knob"]) == {"plate": "dependency", "knob": "named", "panel": "user", "rail": "dependency"}


def test_a_scoped_build_builds_only_the_closure_and_reports_reasons(scoped):
    scenes, models = scoped
    out = build.run("build", scenes, models, ["knob"])
    assert out["ok"]
    assert out["reasons"] == {"plate": "dependency", "knob": "named", "rail": "dependency", "panel": "user"}
    assert set(out["scenes"]) == set(out["reasons"])
    assert not (models / "kit" / "other").exists()          # the user's second dependency was built; the unrelated scene was not
    assert (models / "kit" / "rail" / "rail.glb").is_file()


def test_a_scoped_build_and_verify_leave_unrelated_scenes_alone(scoped):
    scenes, models = scoped
    assert build.run("build", scenes, models)["ok"]
    other = models / "kit" / "other" / "other.glb"
    stale = models / "kit" / "other" / "component.yaml"
    stale.write_text(stale.read_text().replace("width: 10", "width: 11"))
    other.unlink()
    before = snapshot(models)
    out = build.run("build", scenes, models, ["plate"])
    assert out["ok"] and out["changed"] == [] and snapshot(models) == before
    ver = build.run("verify", scenes, models, ["plate"])
    assert ver["ok"] and ver["problems"] == []
    assert not build.run("verify", scenes, models)["ok"]      # the unscoped verify still sees it


def test_a_scoped_build_of_a_part_fails_when_a_user_breaks_and_writes_nothing(scoped):
    scenes, models = scoped
    build.run("build", scenes, models)
    before = snapshot(models)
    write_scene(scenes, "plate", width=20)
    out = build.run("build", scenes, models, ["plate"])
    assert not out["ok"] and out["failed"] == "knob" and "fits what it uses (20 mm)" in out["error"]
    assert snapshot(models) == before


@pytest.mark.parametrize("mode", ["check", "build", "verify"])
def test_an_unknown_slug_fails_naming_it_and_writes_nothing(scoped, mode):
    scenes, models = scoped
    out = build.run(mode, scenes, models, ["plate", "nope"])
    assert not out["ok"] and out["failed"] == "nope" and "'nope'" in out["error"]
    assert snapshot(models) == {}


def test_the_cli_takes_slugs(scoped, monkeypatch, capsys):
    from cadkit import cli
    scenes, models = scoped
    seen = []
    monkeypatch.setattr(build, "run", lambda mode, slugs=None: seen.append((mode, slugs)) or {"ok": True})
    for mode in ("check", "build", "verify"):
        assert cli.main([mode, "a", "b"]) == 0 and cli.main([mode]) == 0
    assert seen[0] == ("check", ["a", "b"]) and seen[1] == ("check", [])
