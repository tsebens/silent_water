"""A scene's GLB depends on its own build script only, never on what was built before it in the same process."""
import shutil
from pathlib import Path

import pytest

from cadkit import build, library

SLUGS = ("giant_kelp", "hermit_crab")   # the scenes that drifted by a triangle or two before #1639
# Built first, in the same process: scenes that share the helpers of the two above (another kelp, another crab, a
# skinned animal) and one mechanical part, which meshes through the same `tessellate()`. All sort before `giant_kelp`.
BEFORE = ("brittle_star", "bullwhip_kelp", "crab", "gauge")


def _glbs(models: Path) -> dict[str, bytes]:
    return {p.relative_to(models).as_posix(): p.read_bytes()
            for slug in SLUGS for p in sorted(models.rglob("*.glb")) if p.parent.name == slug}


def _build_into(tmp_path, name: str, scenes_dir: Path) -> dict[str, bytes]:
    models = tmp_path / name
    models.mkdir()
    r = build.run("build", scenes_dir, models)
    assert r["ok"], r
    return _glbs(models)


@pytest.mark.slow
@pytest.mark.scenes(*SLUGS, *BEFORE)
def test_a_scene_built_alone_matches_the_same_scene_built_after_others(tmp_path):
    """Once built after every scene (23 minutes by 2026-12, #2292); now after a few that share its helpers."""
    alone = _build_into(tmp_path, "alone", _scenes(tmp_path, "alone_scenes", SLUGS))
    after = _build_into(tmp_path, "after", _scenes(tmp_path, "after_scenes", (*BEFORE, *SLUGS)))
    assert alone and alone.keys() == after.keys()
    for rel in alone:
        assert alone[rel] == after[rel], f"{rel} depends on what was built before it"


def _scenes(tmp_path, name: str, slugs) -> Path:
    d = tmp_path / name
    d.mkdir()
    for slug in slugs:
        shutil.copy(build.SCENES_DIR / f"{slug}.py", d)
    return d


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
