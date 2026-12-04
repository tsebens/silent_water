"""Verify of baked scenes: maps are checked against their GLB (stamp), not by PNG bytes; a baked scene's budget is its cap."""
from pathlib import Path

import pytest
from PIL import Image

from cadkit import build, drift, library
from cadkit.solids import Solid, box, export_solids_glb

KINDS = ("normal", "ao", "edges")


def make_glb(path: Path, width: float) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    export_solids_glb([Solid(box(width, 10, 10), "trim_black")], path, "N")
    return path


def make_maps(glb: Path) -> list[Path]:
    out = []
    for k in KINDS:
        png = glb.with_name(f"{glb.stem}_{k}.png")
        Image.new("RGB", (4, 4), (128, 128, 255)).save(png)
        drift.stamp_map(png, glb)
        out.append(png)
    return out


@pytest.fixture
def trees(tmp_path, monkeypatch):
    monkeypatch.setattr(library, "_root", tmp_path)
    """A committed tree and a staged one, both holding the same freshly baked scene."""
    com, stg = tmp_path / "com" / "s", tmp_path / "stg" / "s"
    for d in (com, stg):
        make_maps(make_glb(d / "s.glb", 50))
    return com, stg


def problems(com: Path, stg: Path, name: str = "s_ao.png") -> list[str]:
    return drift.map_problems(com / name, com / "s.glb", stg / "s.glb")


def test_a_fresh_set_passes(trees):
    com, stg = trees
    for k in KINDS:
        assert problems(com, stg, f"s_{k}.png") == []


def test_a_missing_map_fails(trees):
    com, stg = trees
    (com / "s_ao.png").unlink()
    assert "missing" in problems(com, stg)[0]


def test_a_map_baked_for_a_different_glb_fails(trees):
    com, stg = trees
    make_maps(make_glb(com / "other.glb", 80))
    (com / "s_ao.png").write_bytes((com / "other_ao.png").read_bytes())
    assert "different GLB" in problems(com, stg)[0]


def test_a_map_older_than_the_geometry_fails(trees):
    com, stg = trees
    make_glb(stg / "s.glb", 90)             # the build script now makes a bigger part
    make_glb(com / "s.glb", 90)             # and the GLB was rebuilt and committed, but the maps were not
    assert "different GLB" in problems(com, stg)[0]
    make_maps(com / "s.glb")                # maps re-stamped onto the new GLB: fresh again
    assert problems(com, stg) == []
    make_glb(stg / "s.glb", 120)            # geometry moved on without a rebuild of the committed set
    assert "stale" in problems(com, stg)[0]


def test_an_unstamped_map_fails(trees):
    com, stg = trees
    Image.new("RGB", (4, 4)).save(com / "s_ao.png")
    assert "no bake stamp" in problems(com, stg)[0]


def test_pixels_are_not_compared(trees):
    com, stg = trees
    Image.new("RGB", (4, 4), (0, 0, 0)).save(stg / "s_ao.png")       # a different bake of the same geometry
    assert problems(com, stg) == []


def test_compare_names_the_failing_map(trees):
    com, stg = trees
    (com / "s_edges.png").unlink()
    models, staging = com.parent, stg.parent
    built = {"s": {"group": "g", "files": [stg / f"s_{k}.png" for k in KINDS]}}
    out = build.compare(built, staging, models)
    assert any("s/s_edges.png: missing" in p for p in out) or any("s_edges.png: missing" in p for p in out)


def test_the_budget_of_a_baked_scene_is_its_cap(monkeypatch):
    entry = {"triangles": 20000, "bake": {"cap": 30000}}
    monkeypatch.setattr(build.library, "entry", lambda slug: entry)
    build._check_budget("hatch", "kit")                 # far over kit's 1500, under its own cap
    entry["triangles"] = 30001
    with pytest.raises(build.BuildFailed, match="bake cap is 30000"):
        build._check_budget("hatch", "kit")


def test_an_unbaked_scene_still_uses_the_group_budget(monkeypatch):
    monkeypatch.setattr(build.library, "entry", lambda slug: {"triangles": build.library.TRIANGLE_BUDGET["kit"] + 1})
    with pytest.raises(build.BuildFailed, match="budget for kit"):
        build._check_budget("x", "kit")
