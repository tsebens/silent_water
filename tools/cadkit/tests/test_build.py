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


def _fake_glbs(tmp_path, monkeypatch, surfaces_a, surfaces_b, bounds_b=((0, 0, 0), (1, 1, 1))):
    """Two files with different bytes whose read_glb results are the given surfaces."""
    a, b = tmp_path / "a.glb", tmp_path / "b.glb"
    a.write_bytes(b"a")
    b.write_bytes(b"b")
    held = {a: {"surfaces": surfaces_a, "bounds": [[0, 0, 0], [1, 1, 1]]},
            b: {"surfaces": surfaces_b, "bounds": [list(bounds_b[0]), list(bounds_b[1])]}}
    monkeypatch.setattr("cadkit.solids.read_glb", lambda p: held[p])
    return a, b


def test_sync_check_allows_a_triangle_or_two_between_machines(tmp_path, monkeypatch):
    # The measured case: giant_kelp built 2862 triangles on one machine and 2864 on another, same bounds.
    a, b = _fake_glbs(tmp_path, monkeypatch, {"kelp_olive": 2862, "stipe": 572}, {"kelp_olive": 2864, "stipe": 572})
    assert build._same_mesh(a, b)
    a, b = _fake_glbs(tmp_path, monkeypatch, {"bolt": 12}, {"bolt": 14})
    assert build._same_mesh(a, b), "small surfaces get the two-triangle allowance too"


def test_sync_check_still_fails_a_real_difference(tmp_path, monkeypatch):
    a, b = _fake_glbs(tmp_path, monkeypatch, {"kelp_olive": 2862}, {"kelp_olive": 2900})
    assert not build._same_mesh(a, b), "over half a percent is a different model"
    a, b = _fake_glbs(tmp_path, monkeypatch, {"bolt": 12}, {"bolt": 15})
    assert not build._same_mesh(a, b)
    a, b = _fake_glbs(tmp_path, monkeypatch, {"kelp_olive": 2862}, {"kelp_gold": 2862})
    assert not build._same_mesh(a, b), "a renamed surface is a different model"
    a, b = _fake_glbs(tmp_path, monkeypatch, {"kelp_olive": 2862}, {"kelp_olive": 2864}, ((0, 0, 0), (1, 1, 1.001)))
    assert not build._same_mesh(a, b), "the grace never covers a change of bounds"


def test_sync_check_entry_grace_covers_only_the_triangle_count(tmp_path):
    a, b = tmp_path / "a.yaml", tmp_path / "b.yaml"
    a.write_text("slug: crab\nsummary: a crab\ntriangles: 3128\n")
    b.write_text("slug: crab\nsummary: a crab\ntriangles: 3130\n")
    assert build._same_entry(a, b)
    b.write_text("slug: crab\nsummary: a crab\ntriangles: 3200\n")
    assert not build._same_entry(a, b)
    b.write_text("slug: crab\nsummary: edited by hand\ntriangles: 3130\n")
    assert not build._same_entry(a, b)
