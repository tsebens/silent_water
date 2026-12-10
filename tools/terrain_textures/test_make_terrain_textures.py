"""Run with `uv run pytest` in tools/terrain_textures."""
import io
from pathlib import Path

import numpy as np
from PIL import Image

import make_terrain_textures as mt

ASSETS = Path(__file__).resolve().parents[2] / "assets" / "palette" / "textures"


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
    assert _bytes(x["rock_detail"]) != _bytes(y["rock_detail"])


def test_expected_files(tmp_path):
    names = {p.name for p in mt.write(tmp_path)}
    want = {f"{l}_{k}.png" for l in mt.LAYERS for k in ("detail", "normal")} | {"macro_variation.png"}
    want |= {f"{l}_roughness.png" for l in mt.SOFT_LAYERS}
    want |= {f"{mt.ARRAY_STEM}.webp"}
    assert names == want


def _committed_maps() -> dict[str, Image.Image]:
    maps = {}
    for layer in mt.LAYERS:
        for kind in ("detail", "normal", "roughness"):
            f = ASSETS / layer / f"{layer}_{kind}.png"
            if f.exists():
                maps[f"{layer}_{kind}"] = Image.open(f)
    return maps


def test_the_layer_array_packs_each_layer_into_one_slice():
    """#2332: slice i is LAYERS[i]; R detail, G roughness (neutral without one), B/A the normal's x/y."""
    maps = _committed_maps()
    arr = np.asarray(mt.pack_layers(maps))
    n = mt.SOFT_SIZE
    assert arr.shape == (n * len(mt.LAYERS), n, 4)
    for i, layer in enumerate(mt.LAYERS):
        s = arr[i * n:(i + 1) * n]
        assert np.array_equal(s[..., 0], np.asarray(maps[f"{layer}_detail"])), layer
        normal = np.asarray(maps[f"{layer}_normal"])
        assert np.array_equal(s[..., 2], normal[..., 0]) and np.array_equal(s[..., 3], normal[..., 1]), layer
        if layer in mt.SOFT_LAYERS:
            assert np.array_equal(s[..., 1], np.asarray(maps[f"{layer}_roughness"])), layer
        else:
            assert (s[..., 1] == mt.NEUTRAL_ROUGHNESS).all(), layer


def test_the_committed_layer_array_matches_the_committed_layers():
    """Fast check of the committed array (the full regeneration test covers it too, slowly)."""
    committed = ASSETS / mt.ARRAY_STEM / f"{mt.ARRAY_STEM}.webp"
    assert np.array_equal(np.asarray(Image.open(committed)), np.asarray(mt.pack_layers(_committed_maps())))
    assert committed.stat().st_size < 5 * 1024 * 1024, "within the repository's file size limit"


def _edge_ok(a: np.ndarray) -> bool:
    a = a.astype(float)
    wrap = max(np.abs(a[:, 0] - a[:, -1]).mean(), np.abs(a[0] - a[-1]).mean())
    inner = max(np.abs(a[:, 1:] - a[:, :-1]).mean(), np.abs(a[1:] - a[:-1]).mean())
    return wrap <= inner * 1.5 + 1.0


def test_opposite_edges_match():
    for stem, img in mt.generate(mt.DEFAULT_SEED).items():
        assert _edge_ok(np.asarray(img)), stem


def test_normals_unit_length():
    for layer in mt.LAYERS:
        n = np.asarray(mt.generate(3)[f"{layer}_normal"]).astype(float) / 255.0 * 2 - 1
        assert np.abs(np.linalg.norm(n, axis=-1) - 1).max() < 0.03, layer
        assert n[..., 2].min() > 0, layer


def test_detail_has_contrast():
    for layer in mt.LAYERS:
        # Every layer is calm by design (slow tone, little grain), so the floor is low.
        floor = 8
        assert np.asarray(mt.generate(3)[f"{layer}_detail"]).std() > floor, layer


def test_cliff_rock_has_no_strata():
    """Row means of an isotropic texture do not vary far more than column means."""
    a = np.asarray(mt.generate(mt.DEFAULT_SEED)["cliff_rock_detail"]).astype(float)
    assert a.mean(axis=1).std() < 2.0 * a.mean(axis=0).std() + 3.0


def test_committed_pngs_are_default_seed_output(tmp_path):
    for p in mt.write(tmp_path, mt.DEFAULT_SEED):
        assert (ASSETS / p.parent.name / p.name).read_bytes() == p.read_bytes(), p.name


def test_sand_and_mud_normals_stay_soft():
    """Calm seabed layers: mean tilt (length of the normal's xy) is low, so no stripe or shimmer at distance."""
    for layer in ("sand", "mud"):
        n = np.asarray(mt.generate(mt.DEFAULT_SEED)[f"{layer}_normal"]).astype(float) / 255.0 * 2 - 1
        assert np.hypot(n[..., 0], n[..., 1]).mean() < 0.3, layer


def test_soft_layers_are_calm_and_their_roughness_is_a_variation():
    """A soft layer is 1024 px, low in tilt overall (gravel less so: it is stones), and its roughness varies about 0.5
    (the material holds the level)."""
    imgs = mt.generate(mt.DEFAULT_SEED)
    for layer in mt.SOFT_LAYERS:
        assert imgs[f"{layer}_detail"].size == (mt.SOFT_SIZE, mt.SOFT_SIZE), layer
        n = np.asarray(imgs[f"{layer}_normal"]).astype(float) / 255.0 * 2 - 1
        assert np.hypot(n[..., 0], n[..., 1]).mean() < (0.3 if layer == "gravel" else 0.12), layer
        rough = np.asarray(imgs[f"{layer}_roughness"]).astype(float) / 255.0
        assert 0.42 < rough.mean() < 0.58 and rough.std() < 0.1, layer


def _tilt(layer):
    n = np.asarray(mt.generate(mt.DEFAULT_SEED)[f"{layer}_normal"]).astype(float) / 255.0 * 2 - 1
    return n, np.hypot(n[..., 0], n[..., 1])


def test_mud_is_a_smooth_field_with_sparse_features():
    """Most of the mud is near flat; a little of it (mounds, pits, burrows) clearly is not."""
    _, tilt = _tilt("mud")
    assert (tilt < 0.08).mean() > 0.85
    assert 0.002 < (tilt > 0.25).mean() < 0.06


def test_sand_ripples_have_one_heading_and_fade_in_patches():
    """Sand's slopes run across the ripples (x) far more than along them, and part of the tile is nearly bare of ripples."""
    n, tilt = _tilt("sand")
    assert np.abs(n[..., 0]).mean() > 2.5 * np.abs(n[..., 1]).mean()
    assert 0.2 < (tilt < 0.03).mean() < 0.8
    assert (tilt > 0.25).mean() < 0.02


def test_gravel_is_separate_stones_in_silt():
    """Gravel has both stones (steep sides) and silt between them (near flat): neither covers the whole tile."""
    _, tilt = _tilt("gravel")
    assert 0.15 < (tilt < 0.05).mean() < 0.7
    assert 0.05 < (tilt > 0.25).mean() < 0.5


def test_every_layer_is_metre_scale():
    imgs = mt.generate(mt.DEFAULT_SEED)
    for layer in mt.LAYERS:
        assert imgs[f"{layer}_detail"].size == (mt.SOFT_SIZE, mt.SOFT_SIZE), layer
        assert (f"{layer}_roughness" in imgs) == (layer in mt.SOFT_LAYERS), layer


def test_rock_is_calm_with_soft_joints():
    """Rock and cliff rock are broad forms, not a cracked network: low mean tilt, and only a little of either is steep."""
    for layer in ("rock", "cliff_rock"):
        _, tilt = _tilt(layer)
        assert tilt.mean() < 0.15, layer
        assert (tilt > 0.4).mean() < 0.03, layer
