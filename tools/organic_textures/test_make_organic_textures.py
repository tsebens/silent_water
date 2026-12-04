"""Run with `uv run pytest` in tools/organic_textures."""
from pathlib import Path

import numpy as np
from PIL import Image

import make_organic_textures as mo

ASSETS = Path(__file__).resolve().parents[2] / "assets" / "palette" / "textures"


def test_same_seed_is_byte_identical(tmp_path):
    a = mo.write(tmp_path / "a", 7)
    b = mo.write(tmp_path / "b", 7)
    assert [p.name for p in a] == [p.name for p in b]
    for pa, pb in zip(a, b):
        assert pa.read_bytes() == pb.read_bytes()


def test_different_seed_differs_for_every_map():
    x, y = mo.generate(1), mo.generate(2)
    for stem in x:
        assert not np.array_equal(np.asarray(x[stem]), np.asarray(y[stem])), stem


def test_expected_files(tmp_path):
    names = {p.relative_to(tmp_path).as_posix() for p in mo.write(tmp_path)}
    assert names == {f"{f}/{f}_{k}.png" for f in mo.FAMILIES for k in mo.KINDS}


def test_sizes_and_modes():
    for stem, img in mo.generate(1).items():
        fam = stem.split("/")[0]
        assert img.size == (mo.SIZES[fam],) * 2 and mo.SIZES[fam] in (256, 512), stem
        assert img.mode == ("RGB" if stem.endswith("_normal") else "L"), stem


def _seam_ok(a: np.ndarray) -> bool:
    """The wrapped difference across the tile edge is no larger than a typical neighbour step inside it."""
    a = a.astype(float)
    wrap = max(np.abs(a[:, 0] - a[:, -1]).mean(), np.abs(a[0] - a[-1]).mean())
    inner = max(np.abs(a[:, 1:] - a[:, :-1]).mean(), np.abs(a[1:] - a[:-1]).mean())
    return wrap <= inner * 1.5 + 1.0


def test_opposite_edges_match():
    for seed in (1, 5):
        for stem, img in mo.generate(seed).items():
            assert _seam_ok(np.asarray(img)), (seed, stem)


def test_float_fields_wrap_exactly():
    """The step across the tile edge is the same kind of step as anywhere else in the field."""
    for fam in mo.FAMILIES:
        h = mo.family_fields(fam, 3)["height"]
        assert h.shape == (mo.SIZES[fam],) * 2
        for axis in (0, 1):
            step = np.abs(h - np.roll(h, 1, axis=axis)).mean(axis=1 - axis)  # mean step per line, wrap step at index 0
            assert step[0] <= step[1:].max() * 1.1, (fam, axis)  # the wrap line is no worse than the worst interior line


def test_value_ranges():
    for fam in mo.FAMILIES:
        f = mo.family_fields(fam, 3)
        for k in ("height", "mask", "roughness"):
            assert f[k].min() >= 0.0 and f[k].max() <= 1.0, (fam, k)
        assert f["height"].min() == 0.0 and f["height"].max() == 1.0, fam
        for k in ("height", "mask", "roughness"):
            assert f[k].std() > 0.04, (fam, k)
        assert f["mask"].max() > 0.9 and f["mask"].min() < 0.1, fam


def test_normals_unit_length_and_up():
    for fam in mo.FAMILIES:
        f = mo.family_fields(fam, 3)
        assert np.abs(np.linalg.norm(f["normal"], axis=-1) - 1).max() < 1e-9, fam
        assert f["normal"][..., 2].min() > 0, fam
        img = np.asarray(mo.generate(3)[f"{fam}/{fam}_normal"]).astype(float) / 255.0 * 2 - 1
        assert np.abs(np.linalg.norm(img, axis=-1) - 1).max() < 0.03, fam


def test_normals_agree_with_height_gradient():
    for fam in mo.FAMILIES:
        f = mo.family_fields(fam, 3)
        h, n = f["height"], f["normal"]
        s = h.shape[0]
        gx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.5 * s / 256.0
        gy = (np.roll(h, 1, axis=0) - np.roll(h, -1, axis=0)) * 0.5 * s / 256.0
        # slope recovered from the normal: -nx/nz = strength * dh/dx
        sx = -n[..., 0] / n[..., 2] / (mo.NORMAL_STRENGTH[fam] * 4.0)
        sy = -n[..., 1] / n[..., 2] / (mo.NORMAL_STRENGTH[fam] * 4.0)
        assert np.abs(sx - gx).max() < 1e-9 and np.abs(sy - gy).max() < 1e-9, fam
        # rising to the right tilts the normal left (-X)
        ramp = np.tile(np.linspace(0, 1, 64, endpoint=False), (64, 1)) * 0.5
        assert mo.normal_from_height(ramp, 4.0)[:, 10:50, 0].max() < 0


def test_maps_line_up():  # shell is the reference; every family is checked below
    """Detail is the height; the normal's tilt is zero where the detail is flat and nonzero on the relief."""
    for fam in mo.FAMILIES:
        f = mo.family_fields(fam, 1)
        tilt = np.hypot(f["normal"][..., 0], f["normal"][..., 1])
        assert np.corrcoef(tilt.ravel(), np.hypot(*np.gradient(f["height"])).ravel())[0, 1] > 0.5, fam


def test_directional_families_run_along_v():
    """Fibrous detail varies less along V (the strand direction) than across it."""
    assert set(mo.DIRECTIONAL) == {"fibrous"}
    for fam in mo.DIRECTIONAL:
        for seed in (1, 3, 9):
            h = mo.family_fields(fam, seed)["height"]
            along_v = np.abs(np.roll(h, -1, axis=0) - h).mean()
            across = np.abs(np.roll(h, -1, axis=1) - h).mean()
            assert along_v < across * 0.6, (fam, seed, along_v, across)


def test_committed_pngs_are_default_seed_output(tmp_path):
    for p in mo.write(tmp_path, mo.DEFAULT_SEED):
        rel = p.relative_to(tmp_path)
        assert (ASSETS / rel).read_bytes() == p.read_bytes(), rel.as_posix()
