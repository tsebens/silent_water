import shutil
from pathlib import Path

import pytest
from PIL import Image

from cadkit import bake, blender_bake, drift, library
from cadkit.blender_bake import Runner
from cadkit.solids import Solid, box, export_solids_glb

NATIVE = Runner("native", "/usr/bin/blender")
DOCKER = Runner("docker", "/usr/bin/docker", "img:1")


def _fake_blender(calls, size=(8, 8)):
    """Stands in for Blender: writes the three maps and the game GLB where the real script would."""
    def run(cmd):
        calls.append(cmd)
        i = cmd.index("--")
        out, low = Path(cmd[i + 2]), Path(cmd[cmd.index("--low") + 1])
        for k in blender_bake.KINDS:
            Image.new("RGB", size, (128, 128, 255)).save(out / f"{low.stem}_{k}.png")
        shutil.copyfile(low, out / low.name)
        return ""
    return run


@pytest.fixture
def files(tmp_path, monkeypatch):
    monkeypatch.setattr(library, "_root", tmp_path / "models")
    glb = tmp_path / "models" / "scene" / "part.glb"
    glb.parent.mkdir(parents=True)
    export_solids_glb([Solid(box(50, 10, 10), "trim_black")], glb, "N")
    hi = tmp_path / "work" / "part_hi.glb"
    hi.parent.mkdir()
    hi.write_bytes(b"high")
    return glb, hi


def test_the_native_command_runs_the_script_headless(tmp_path):
    cmd = blender_bake.command(NATIVE, tmp_path, tmp_path / "o", tmp_path / "h.glb", tmp_path / "l.glb")
    assert cmd[:4] == ["/usr/bin/blender", "-b", "--factory-startup", "-P"]
    assert cmd[4] == str(blender_bake.SCRIPT) and blender_bake.SCRIPT.is_file()
    assert cmd[cmd.index("--") + 1] == str(tmp_path / "h.glb")


def test_the_docker_command_mounts_the_repo_and_uses_container_paths(tmp_path):
    root = library.REPO
    cmd = blender_bake.command(DOCKER, root, root / "w" / "o", root / "w" / "h.glb", root / "w" / "l.glb")
    assert cmd[:3] == ["/usr/bin/docker", "run", "--rm"]
    assert f"{root}:/work" in cmd and "img:1" in cmd
    assert cmd[cmd.index("-P") + 1].startswith("/work/")
    assert cmd[cmd.index("--") + 1] == "/work/w/h.glb"


def test_bake_maps_writes_three_maps_with_import_files_beside_the_glb(files, tmp_path, monkeypatch):
    glb, hi = files
    calls = []
    monkeypatch.setattr(blender_bake, "run_blender", _fake_blender(calls))
    library.take_written()
    maps = blender_bake.bake_maps(glb, hi, work=tmp_path / "run", runner=NATIVE, root=tmp_path)
    assert [m.name for m in maps] == ["part_normal.png", "part_ao.png", "part_edges.png"]
    assert all(m.parent == glb.parent and m.is_file() for m in maps)
    assert maps[0].with_suffix(".png.import").read_text().count("compress/normal_map=1") == 1
    assert "compress/mode=0" in maps[1].with_suffix(".png.import").read_text()
    assert set(library.take_written()) == set(maps)
    assert len(calls) == 1 and not list((tmp_path / "run").iterdir())      # the work folder is cleaned up


def test_an_existing_import_file_is_left_alone(files, tmp_path, monkeypatch):
    glb, hi = files
    imp = glb.parent / "part_ao.png.import"
    imp.write_text("godot's own")
    monkeypatch.setattr(blender_bake, "run_blender", _fake_blender([]))
    blender_bake.bake_maps(glb, hi, work=tmp_path / "run", runner=NATIVE, root=tmp_path)
    assert imp.read_text() == "godot's own"


def test_a_bake_that_writes_no_maps_fails_the_build(files, tmp_path, monkeypatch):
    glb, hi = files
    monkeypatch.setattr(blender_bake, "run_blender", lambda cmd: "")
    with pytest.raises(RuntimeError, match="wrote no"):
        blender_bake.bake_maps(glb, hi, work=tmp_path / "run", runner=NATIVE, root=tmp_path)


def test_export_with_bake_runs_the_blender_stage_on_the_high_poly(tmp_path, monkeypatch):
    monkeypatch.setattr(bake, "WORK", tmp_path / "work")
    monkeypatch.setattr(library, "_root", tmp_path / "models")
    got = []
    monkeypatch.setattr(blender_bake, "bake_maps", lambda glb, high, **k: got.append((glb, high)) or [])
    role = sorted(library.roles())[0]
    out = tmp_path / "models" / "scene" / "x.glb"
    export_solids_glb([Solid(box(200, 120, 30), role)], out, "X",
                      bake={"target_triangles": 600, "cap": 2000, "fillet_mm": 3})
    assert got == [(out, tmp_path / "work" / "scene" / "x_hi.glb")]


def test_runner_choice_follows_the_environment(monkeypatch):
    monkeypatch.setenv("ASSET_BLENDER_RUNNER", "native")
    monkeypatch.setenv("ASSET_BLENDER_BIN", "/nonexistent/blender")
    with pytest.raises(blender_bake.BlenderUnavailable):
        blender_bake.resolve_runner()
    monkeypatch.setenv("ASSET_BLENDER_RUNNER", "bogus")
    with pytest.raises(ValueError):
        blender_bake.resolve_runner()


def test_baked_maps_match_within_sampling_noise(tmp_path):
    a, b, c = tmp_path / "a.png", tmp_path / "b.png", tmp_path / "c.png"
    Image.new("L", (4, 4), 100).save(a)
    Image.new("L", (4, 4), 101).save(b)
    Image.new("L", (4, 4), 200).save(c)
    assert drift.file_problems(a, b) == [] and drift.file_problems(a, c)


@pytest.mark.skipif(not blender_bake.available(), reason="Blender is not installed")
def test_blender_bakes_a_real_part(tmp_path, monkeypatch):
    monkeypatch.setattr(library, "_root", tmp_path / "models")
    monkeypatch.setattr(bake, "WORK", tmp_path / "work")
    role = sorted(library.roles())[0]
    out = tmp_path / "models" / "scene" / "part.glb"
    export_solids_glb([Solid(box(200, 120, 30), role)], out, "X",
                      bake={"target_triangles": 600, "cap": 2000, "fillet_mm": 3})
    for k in blender_bake.KINDS:
        png = out.parent / f"part_{k}.png"
        assert png.is_file() and Image.open(png).size[0] >= 256
    # the rewritten GLB keeps the role as the material name (no Blender ".001" suffix), so the importer finds the role
    import json, struct
    blob = out.read_bytes()
    jlen = struct.unpack("<I", blob[12:16])[0]
    names = [m["name"] for m in json.loads(blob[20:20 + jlen])["materials"]]
    assert names == [role]
