"""Generate the terrain layers' tileable detail and normal textures, and the macro-variation texture.

    uv run tools/terrain_textures/make_terrain_textures.py [--seed N] [--out DIR]     # default seed 1, assets/palette/textures/<surface>/

(run it from tools/terrain_textures with `uv run make_terrain_textures.py` to use that folder's pyproject.)

Outputs, for each layer in LAYERS (mud, sand, gravel, rock, cliff_rock), all built in metres at 1024 x 1024 over 4 m
(terrain.gdshader's detail_scale_m), with normals from the true slopes:
    <layer>_detail.png     8-bit greyscale tone (0.5 = neutral)
    <layer>_normal.png     8-bit RGB tangent-space normal (OpenGL, +Y up), encoded n * 0.5 + 0.5
    <layer>_roughness.png  8-bit greyscale, soft layers only: a variation about 0.5 (the material holds the level)
and macro_variation.png, 512 x 512 greyscale, low-frequency variation used to break repetition.

The shader does not read the per-layer files: it reads terrain_layers/terrain_layers.webp (#2332), a texture array of
one 1024 x 1024 slice per layer in LAYERS order, stacked top to bottom (imported as a 2D array of 5 vertical slices).
A slice packs the layer's maps into RGBA: R detail, G roughness (0.5, neutral, for the hard layers), B and A the normal's
x and y (its z is rebuilt in the shader). One fetch reads all of a layer. The per-layer files stay as the reviewable
output; the array is packed from them (pack_layers), so the two always agree. The array is lossless WebP, not PNG: as a
PNG it is over the repository's 5 MB file limit (tools/check_asset_sizes.py), as WebP about 4.7 MB, pixel for pixel the same.

Soft layers (soft_ground.py, M33.3 #2330) are a calm surface carrying a few distinct forms: mud has mounds, burrow
openings, pits and trails; sand low wandering ripples; gravel separate rounded stones in silt. Hard layers
(hard_ground.py, #2344) are broad forms with little grain: rock a weathered pavement with soft joints and silt in the
lows, cliff rock rougher isotropic lumps and fractures.

Textures are greyscale or normals only: colour comes from the palette. Every texture tiles seamlessly: all noise is
periodic on the texture size. Deterministic: the same seed gives the same bytes (numpy's PCG64 stream plus plain
float arithmetic; no FFT, no threads). No strata banding in cliff rock: its pattern is isotropic.
"""
from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from PIL import Image

import hard_ground
import soft_ground

DEFAULT_SEED = 1
MACRO_SIZE = 512
LAYERS = ("mud", "sand", "gravel", "rock", "cliff_rock")
# Every layer is built in metres (a diver stands on it): the soft ones by soft_ground.py, with a roughness map, the hard
# ones by hard_ground.py, without.
BUILDERS = {"mud": soft_ground.mud, "sand": soft_ground.sand, "gravel": soft_ground.gravel,
            "rock": hard_ground.rock, "cliff_rock": hard_ground.cliff_rock}
SOFT_LAYERS = ("mud", "sand", "gravel")
SOFT_SIZE = 1024
# How much a layer's true slopes are exaggerated in its normal map.
SOFT_RELIEF = {"mud": 1.5, "sand": 1.0, "gravel": 1.0, "rock": 1.0, "cliff_rock": 1.0}
# The texture array the shader reads: folder and file stem.
ARRAY_STEM = "terrain_layers"
# A layer without a roughness map packs this (neutral: the material's per-layer value holds).
NEUTRAL_ROUGHNESS = 128


def _smooth(t: np.ndarray) -> np.ndarray:
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


def value_noise(rng: np.random.Generator, size: int, cells: int) -> np.ndarray:
    """Periodic value noise on a cells x cells lattice, sampled at size x size. Range 0..1."""
    lattice = rng.random((cells, cells))
    coord = np.arange(size) * (cells / size)
    i0 = np.floor(coord).astype(int)
    f = _smooth(coord - i0)
    i0 %= cells
    i1 = (i0 + 1) % cells
    a = lattice[np.ix_(i0, i0)]
    b = lattice[np.ix_(i0, i1)]
    c = lattice[np.ix_(i1, i0)]
    d = lattice[np.ix_(i1, i1)]
    fy = f[:, None]
    fx = f[None, :]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def fbm(rng: np.random.Generator, size: int, cells: int, octaves: int, gain: float = 0.5,
        ridged: bool = False) -> np.ndarray:
    """Fractal sum of periodic value noise, normalised to 0..1."""
    total = np.zeros((size, size))
    amp, norm = 1.0, 0.0
    for _ in range(octaves):
        n = value_noise(rng, size, cells)
        if ridged:
            n = 1.0 - np.abs(n * 2.0 - 1.0)
        total += amp * n
        norm += amp
        amp *= gain
        cells *= 2
    return total / norm


def _norm01(a: np.ndarray) -> np.ndarray:
    lo, hi = float(a.min()), float(a.max())
    return (a - lo) / (hi - lo) if hi > lo else np.full_like(a, 0.5)


def macro_variation(rng: np.random.Generator) -> np.ndarray:
    return _norm01(fbm(rng, MACRO_SIZE, 3, 5, 0.55))


def to_u8(a: np.ndarray) -> np.ndarray:
    return np.clip(np.floor(a * 255.0 + 0.5), 0, 255).astype(np.uint8)


def generate(seed: int = DEFAULT_SEED) -> dict[str, Image.Image]:
    """All textures for a seed, keyed by file stem. Each layer draws from its own stream so layers are independent."""
    out: dict[str, Image.Image] = {}
    for i, layer in enumerate(LAYERS):
        rng = np.random.Generator(np.random.PCG64([seed, i]))
        maps = BUILDERS[layer](rng, SOFT_SIZE)
        out[f"{layer}_detail"] = Image.fromarray(to_u8(maps.detail), "L")
        n = soft_ground.normal_from_height_m(maps.height_m, SOFT_RELIEF[layer])
        out[f"{layer}_normal"] = Image.fromarray(to_u8(n * 0.5 + 0.5), "RGB")
        if maps.roughness is not None:
            out[f"{layer}_roughness"] = Image.fromarray(to_u8(maps.roughness), "L")
    rng = np.random.Generator(np.random.PCG64([seed, len(LAYERS)]))
    out["macro_variation"] = Image.fromarray(to_u8(macro_variation(rng)), "L")
    return out


def pack_layers(maps: dict[str, Image.Image]) -> Image.Image:
    """The layers' texture array: one RGBA slice per layer in LAYERS order, stacked top to bottom.
    R detail, G roughness (NEUTRAL_ROUGHNESS where a layer has none), B and A the normal's x and y."""
    slices = []
    for layer in LAYERS:
        detail = np.asarray(maps[f"{layer}_detail"].convert("L"))
        normal = np.asarray(maps[f"{layer}_normal"].convert("RGB"))
        rough_img = maps.get(f"{layer}_roughness")
        rough = np.asarray(rough_img.convert("L")) if rough_img is not None else np.full_like(detail, NEUTRAL_ROUGHNESS)
        slices.append(np.stack([detail, rough, normal[..., 0], normal[..., 1]], axis=-1))
    return Image.fromarray(np.concatenate(slices, axis=0), "RGBA")


def save_array(img: Image.Image, path: Path) -> None:
    """Lossless WebP; exact keeps every channel's value, whatever the alpha (the alpha is a normal's y, not coverage)."""
    img.save(path, format="WEBP", lossless=True, quality=100, method=4, exact=True)


def write(out_dir: Path, seed: int = DEFAULT_SEED) -> list[Path]:
    out_dir.mkdir(parents=True, exist_ok=True)
    paths = []
    maps = generate(seed)
    for stem, img in maps.items():
        surface = stem.removesuffix("_detail").removesuffix("_normal").removesuffix("_roughness")  # one folder per surface
        (out_dir / surface).mkdir(parents=True, exist_ok=True)
        p = out_dir / surface / f"{stem}.png"
        img.save(p, format="PNG", optimize=True)  # no metadata: PIL writes none by default
        paths.append(p)
    (out_dir / ARRAY_STEM).mkdir(parents=True, exist_ok=True)
    p = out_dir / ARRAY_STEM / f"{ARRAY_STEM}.webp"
    save_array(pack_layers(maps), p)
    paths.append(p)
    return paths


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--seed", type=int, default=DEFAULT_SEED)
    ap.add_argument("--out", type=Path, default=Path(__file__).resolve().parents[2] / "assets" / "palette" / "textures")
    args = ap.parse_args()
    for p in write(args.out, args.seed):
        print(p)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
