"""Run with `uv run pytest` in tools/interior_textures."""
import io
from pathlib import Path

import numpy as np
from PIL import Image

import make_interior_textures as mt

ASSETS = Path(__file__).resolve().parents[2] / "assets" / "palette" / "textures"
STATES = [s for surf in mt.SURFACES for s in (surf, surf + "_worn")]


def _bytes(img: Image.Image) -> bytes:
    buf = io.BytesIO()
    img.save(buf, format="PNG", optimize=True)
    return buf.getvalue()


def test_same_seed_is_byte_identical(tmp_path):
    a = mt.write(tmp_path / "a", 7)
    b = mt.write(tmp_path / "b", 7)
    assert [p.name for p in a] == [p.name for p in b]
    for pa, pb in zip(a, b):
        assert pa.read_bytes() == pb.read_bytes()


def test_different_seed_differs():
    x, y = mt.generate(1), mt.generate(2)
    assert _bytes(x["hull_plate_detail"]) != _bytes(y["hull_plate_detail"])


def test_expected_files(tmp_path):
    names = {p.name for p in mt.write(tmp_path)}
    want = {f"{s}_{k}.png" for s in STATES for k in ("detail", "normal", "roughness")}
    assert names == want
    assert len(names) == 48


def test_sizes():
    for stem, img in mt.generate(mt.DEFAULT_SEED).items():
        assert img.size == (mt.SIZE, mt.SIZE), stem


def test_no_colour():
    """Detail and roughness are single-channel; normals are the only RGB maps."""
    for stem, img in mt.generate(mt.DEFAULT_SEED).items():
        if stem.endswith("_normal"):
            assert img.mode == "RGB", stem
        else:
            assert img.mode == "L", stem
            a = np.asarray(img.convert("RGB"))
            assert (a[..., 0] == a[..., 1]).all() and (a[..., 1] == a[..., 2]).all(), stem


def _edge_ok(a: np.ndarray) -> bool:
    a = a.astype(float)
    wrap = max(np.abs(a[:, 0] - a[:, -1]).mean(), np.abs(a[0] - a[-1]).mean())
    inner = max(np.abs(a[:, 1:] - a[:, :-1]).mean(), np.abs(a[1:] - a[:-1]).mean())
    return wrap <= inner * 1.5 + 1.0


def test_opposite_edges_match():
    for stem, img in mt.generate(mt.DEFAULT_SEED).items():
        assert _edge_ok(np.asarray(img)), stem


def test_normals_unit_length():
    tex = mt.generate(3)
    for s in STATES:
        n = np.asarray(tex[f"{s}_normal"]).astype(float) / 255.0 * 2 - 1
        assert np.abs(np.linalg.norm(n, axis=-1) - 1).max() < 0.03, s
        assert n[..., 2].min() > 0, s


def test_detail_has_contrast():
    tex = mt.generate(3)
    for surf in mt.SURFACES:
        assert np.asarray(tex[f"{surf}_detail"]).std() > 4, surf


def test_worn_is_smoother_and_shinier():
    tex = mt.generate(mt.DEFAULT_SEED)
    for surf in mt.SURFACES:
        rough = np.asarray(tex[f"{surf}_roughness"]).astype(float)
        wrough = np.asarray(tex[f"{surf}_worn_roughness"]).astype(float)
        assert wrough.mean() < rough.mean() - 20, surf
        assert wrough.max() < 0.55 * 255, surf
        # smoother: less relief
        n = np.asarray(tex[f"{surf}_normal"]).astype(float)
        wn = np.asarray(tex[f"{surf}_worn_normal"]).astype(float)
        assert wn[..., :2].std() < n[..., :2].std(), surf


def test_committed_pngs_are_default_seed_output(tmp_path):
    for p in mt.write(tmp_path, mt.DEFAULT_SEED):
        assert (ASSETS / p.relative_to(tmp_path)).read_bytes() == p.read_bytes(), p.name


def test_default_metal_is_calmer_and_glossier_than_matte_panel():
    """The shared interior metal: no more relief or normal strength than matte_panel, and a lower base roughness."""
    assert "default_metal" in mt.SURFACES
    assert mt.NORMAL_STRENGTH["default_metal"] <= mt.NORMAL_STRENGTH["matte_panel"]
    assert mt.BASE_ROUGHNESS["default_metal"] < mt.BASE_ROUGHNESS["matte_panel"]
    tex = mt.generate(mt.DEFAULT_SEED)
    for state in ("", "_worn"):
        dm = np.asarray(tex[f"default_metal{state}_detail"]).astype(float)
        mp = np.asarray(tex[f"matte_panel{state}_detail"]).astype(float)
        assert dm.std() <= mp.std(), state
    dm_n = np.asarray(tex["default_metal_normal"]).astype(float)
    mp_n = np.asarray(tex["matte_panel_normal"]).astype(float)
    assert dm_n[..., :2].std() <= mp_n[..., :2].std()
    dm_r = np.asarray(tex["default_metal_roughness"]).astype(float)
    mp_r = np.asarray(tex["matte_panel_roughness"]).astype(float)
    assert dm_r.mean() < mp_r.mean()
    # the worn variant is glossier still
    assert np.asarray(tex["default_metal_worn_roughness"]).astype(float).mean() < dm_r.mean() - 20
