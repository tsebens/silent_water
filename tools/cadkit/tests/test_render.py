"""The render command per group, without Vulkan: only facilities get the seabed patch (tests/scene_shot.gd)."""
from pathlib import Path

from cadkit import library, render


def test_facilities_get_the_seabed_flag(monkeypatch):
    monkeypatch.setenv("GODOT", "godot")
    cams = Path("/nonexistent/cameras.json")
    fac = render.shot_command("facilities", "res://a.tscn", Path("/o"), cams)
    assert "--seabed" in fac and fac[fac.index("--") + 1] == "res://a.tscn"
    for group in ("stations", "kit", "furniture", "organics", "facility_parts", ""):
        cmd = render.shot_command(group, "res://a.tscn", Path("/o"), cams)
        assert "--seabed" not in cmd
        assert cmd == fac[:-1]                       # identical but for the flag


def test_camera_file_and_top_still_pass_through(tmp_path, monkeypatch):
    monkeypatch.setenv("GODOT", "godot")
    f = tmp_path / "cameras.json"
    f.write_text("[]")
    assert str(f) in render.shot_command("facilities", "s", tmp_path, f)
    assert "--top" in render.shot_command("organics", "s", tmp_path, None, top=True)


def test_facility_files_hold_no_ground():
    """The patch is render-only: no facilities scene, GLB or entry names it, so `cadkit verify` needs no rebuild."""
    root = library.REPO / "assets" / "models" / "facilities"
    for p in root.rglob("*"):
        if p.suffix in (".tscn", ".glb", ".yaml"):
            assert b"SeabedPatch" not in p.read_bytes(), p
