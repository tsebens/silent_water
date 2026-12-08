"""A scene's GLB depends on its own build script only, never on what was built before it in the same process."""
import shutil
from pathlib import Path

import pytest

from cadkit import build, library

SLUGS = ("giant_kelp", "hermit_crab")   # the scenes that drifted by a triangle or two before #1639


def _glbs(models: Path) -> dict[str, bytes]:
    return {p.relative_to(models).as_posix(): p.read_bytes()
            for slug in SLUGS for p in sorted(models.rglob("*.glb")) if p.parent.name == slug}


def _build_into(tmp_path, name: str, scenes_dir: Path) -> dict[str, bytes]:
    models = tmp_path / name
    models.mkdir()
    r = build.run("build", scenes_dir, models)
    assert r["ok"], r
    return _glbs(models)


@pytest.mark.nightly     # builds every scene to compare two: nightly only (#2287)
@pytest.mark.slow
@pytest.mark.scenes("*")
def test_a_scene_built_alone_matches_the_same_scene_inside_a_full_build(tmp_path):
    alone_dir = tmp_path / "alone_scenes"
    alone_dir.mkdir()
    for slug in SLUGS:
        shutil.copy(build.SCENES_DIR / f"{slug}.py", alone_dir)
    alone = _build_into(tmp_path, "alone", alone_dir)
    full = _build_into(tmp_path, "full", build.SCENES_DIR)
    assert alone and alone.keys() == full.keys()
    for rel in alone:
        assert alone[rel] == full[rel], f"{rel} depends on what was built before it"


@pytest.mark.slow
@pytest.mark.scenes("navball", "multidisplay")
def test_the_navball_reticle_is_built_without_a_boolean_and_is_the_same_twice(tmp_path):
    """The reticle was once a sphere shell cut by prisms, whose OCCT boolean differed from process to process."""
    scenes = tmp_path / "scenes"
    scenes.mkdir()
    for slug in ("navball", "multidisplay"):
        shutil.copy(build.SCENES_DIR / f"{slug}.py", scenes)
    out = []
    for n in range(2):
        models = tmp_path / f"m{n}"
        models.mkdir()
        assert build.run("build", scenes, models)["ok"]
        out.append(next(models.rglob("navball_reticle.glb")).read_bytes())
    assert out[0] == out[1]
