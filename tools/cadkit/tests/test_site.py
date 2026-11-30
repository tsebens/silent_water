"""cadkit.site: committed site programs pass; each check fails on a broken fixture, naming the part."""
from pathlib import Path

import pytest
import yaml

from cadkit import library, site

FIX = Path(__file__).parent / "fixtures" / "site"
SITES = sorted(p for p in (library.MODELS / "facilities").glob("*/program.yaml") if "elements" in p.read_text(encoding="utf-8"))


def failures(path: Path) -> list[str]:
    return site.check(site.load(path))[0]


def broken(tmp_path: Path, edit) -> list[str]:
    p = yaml.safe_load((FIX / "ok.yaml").read_text(encoding="utf-8"))
    edit(p)
    d = tmp_path / "broken"
    d.mkdir(exist_ok=True)
    (d / "program.yaml").write_text(yaml.safe_dump(p), encoding="utf-8")
    return failures(d / "program.yaml")


def test_committed_sites_exist():
    assert len(SITES) >= 7


@pytest.mark.parametrize("path", SITES, ids=lambda p: p.parent.name)
def test_committed_site_passes(path):
    assert failures(path) == []


def test_ok_fixture_passes():
    assert failures(FIX / "ok.yaml") == []


def test_service_point_out_of_band_named(tmp_path):
    msgs = broken(tmp_path, lambda p: p["service_points"][0].update(y=2.8))
    assert any("service point hatch" in m and "2.8 m above" in m for m in msgs)


def test_blocked_approach_named(tmp_path):
    def edit(p):
        p["elements"].append({"id": "rock", "role": "plinth", "box": [24, 26, -22, -20], "height": 4.0})
    msgs = broken(tmp_path, edit)
    assert any("approach" in m and "crosses rock" in m for m in msgs)


def test_low_docked_keel_named(tmp_path):
    msgs = broken(tmp_path, lambda p: p["elements"][2].update(base_y=4.0))
    assert any("docked" in m and "keel" in m for m in msgs)


def test_cable_break_off_run_named(tmp_path):
    msgs = broken(tmp_path, lambda p: p["cables"][0].update(break_at=[6, -10]))
    assert any("cable c1's break lies on its run" in m for m in msgs)


def test_run_writes_outputs(tmp_path):
    failed, lines, out = site.run(FIX / "ok.yaml", tmp_path / "out")
    assert failed == [] and lines[-1] == "0 problem(s)"
    for name in ("report.txt", "site_plan.png", "site_elevation.png", "layout.json"):
        assert (out / name).is_file()


def _rest_dock(p):
    p["elements"].append({"id": "saddle", "role": "cradle", "box": [-2, 2, -1, 1], "base_y": 3.0, "height": 0.4})
    p["sub_hover"] = {"at": [0, 0], "heading": "x", "dock": {"element": "saddle", "from": "below", "port_at": [0, 0]}}
    p.pop("approach", None)


def test_rest_dock_keel_on_saddle(tmp_path):
    msgs = broken(tmp_path, _rest_dock)
    assert not any("resting on saddle" in m or "connector" in m or "belly port" in m for m in msgs)


def test_rest_dock_blocked_named(tmp_path):
    def edit(p):
        _rest_dock(p)
        p["elements"].append({"id": "mast_x", "role": "mast", "cylinder": {"at": [3, 0.5], "radius": 0.2}, "height": 6.0})
    msgs = broken(tmp_path, edit)
    assert any("resting on saddle" in m and "mast_x" in m for m in msgs)


def test_rest_dock_port_off_saddle_named(tmp_path):
    def edit(p):
        _rest_dock(p)
        p["sub_hover"]["dock"]["port_at"] = [3.5, 0]
    msgs = broken(tmp_path, edit)
    assert any("connector at [3.5, 0] is on saddle" in m for m in msgs)


def test_include_places_turns_and_prefixes(tmp_path):
    mod = {"site": {"sub": {"length_m": 10.0, "width_m": 3.8, "height_m": 3.0, "tower_m": 1.5}},
           "elements": [{"id": "box", "role": "node", "box": [0, 2, -1, 1], "height": 2.0},
                        {"id": "skipme", "role": "node", "box": [5, 6, 5, 6], "height": 1.0}],
           "service_points": [{"id": "door", "element": "box", "at": [2, 0], "y": 1.0, "faces": "east"}],
           "sub_hover": {"at": [0, -20]}}
    (tmp_path / "mod").mkdir()
    (tmp_path / "mod" / "program.yaml").write_text(yaml.safe_dump(mod), encoding="utf-8")
    (tmp_path / ".git").mkdir()
    host = {"site": mod["site"], "elements": [], "sub_hover": {"at": [0, -30]},
            "include": [{"id": "m", "program": "mod/program.yaml", "at": [10, 0], "yaw": 90, "y": 0.5, "skip": ["skipme"]}]}
    (tmp_path / "host").mkdir()
    (tmp_path / "host" / "program.yaml").write_text(yaml.safe_dump(host), encoding="utf-8")
    from cadkit import site as cs
    s = cs.load(tmp_path / "host" / "program.yaml")
    assert set(s.els) == {"m_box"}
    assert s.els["m_box"].box == (9.0, 11.0, 0.0, 2.0) and s.els["m_box"].base == 0.5
    door = s.p["service_points"][0]
    assert door["id"] == "m_door" and door["element"] == "m_box" and door["at"] == [10.0, 2.0] and door["faces"] == "north"


def _include_host(tmp_path, includes, host_els=()):
    mod = {"site": {"sub": {"length_m": 10.0, "width_m": 3.8, "height_m": 3.0, "tower_m": 1.5}},
           "elements": [{"id": "box", "role": "node", "box": [0, 2, -1, 1], "height": 2.0}], "sub_hover": {"at": [0, -20]}}
    (tmp_path / "mod").mkdir(exist_ok=True)
    (tmp_path / "mod" / "program.yaml").write_text(yaml.safe_dump(mod), encoding="utf-8")
    (tmp_path / ".git").mkdir(exist_ok=True)
    host = {"site": mod["site"], "elements": list(host_els), "sub_hover": {"at": [0, -30]}, "include": includes}
    (tmp_path / "host").mkdir(exist_ok=True)
    (tmp_path / "host" / "program.yaml").write_text(yaml.safe_dump(host), encoding="utf-8")
    return tmp_path / "host" / "program.yaml"


def test_include_unknown_skip_named(tmp_path):
    prog = _include_host(tmp_path, [{"id": "m", "program": "mod/program.yaml", "skip": ["bxo"]}])
    with pytest.raises(ValueError, match=r"include m: skip id 'bxo'"):
        site.load(prog)


def test_include_missing_program_named(tmp_path):
    prog = _include_host(tmp_path, [{"id": "m", "program": "mod/nope.yaml"}])
    with pytest.raises(ValueError, match=r"include m: program mod/nope.yaml not found"):
        site.load(prog)


def test_include_duplicate_id_named(tmp_path):
    inc = {"id": "m", "program": "mod/program.yaml"}
    prog = _include_host(tmp_path, [inc, dict(inc, at=[10, 0])])
    with pytest.raises(ValueError, match=r"include m: duplicate include id"):
        site.load(prog)


def test_include_prefixed_collision_named(tmp_path):
    host_el = {"id": "m_box", "role": "node", "box": [20, 22, 0, 2], "height": 1.0}
    prog = _include_host(tmp_path, [{"id": "m", "program": "mod/program.yaml"}], [host_el])
    with pytest.raises(ValueError, match=r"include m: element id 'm_box' collides"):
        site.load(prog)
