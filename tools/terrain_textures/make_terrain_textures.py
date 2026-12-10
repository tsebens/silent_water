"""Generate the terrain layers' tileable detail and normal textures, and the macro-variation texture.

    uv run tools/terrain_textures/make_terrain_textures.py [--seed N] [--out DIR]     # default seed 1, assets/palette/textures/<surface>/

(run it from tools/terrain_textures with `uv run make_terrain_textures.py` to use that folder's pyproject.)

Outputs, for each layer in LAYERS (mud, sand, gravel, rock, cliff_rock):
    <layer>_detail.png   256 x 256, 8-bit greyscale: pattern and relief (0.5 = neutral height)
    <layer>_normal.png   256 x 256, 8-bit RGB tangent-space normal (OpenGL, +Y up), encoded n * 0.5 + 0.5
and macro_variation.png, 512 x 512 greyscale, low-frequency variation used to break repetition.

Soft layers (SOFT_LAYERS: mud and sand) are built differently, by soft_ground.py: in metres, at 1024 x 1024 over the same
4 m, as a calm surface carrying a few distinct forms (mud: mounds, burrow openings, pits, trails; sand: low wandering ripples), with normals from the true
slopes and a third file, <layer>_roughness.png (8-bit greyscale). See M33.3 (#2330).

Textures are greyscale or normals only: colour comes from the palette. Every texture tiles seamlessly: all noise is
periodic on the texture size. Deterministic: the same seed gives the same bytes (numpy's PCG64 stream plus plain
float arithmetic; no FFT, no threads). No strata banding in cliff rock: its pattern is isotropic.
"""
from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from PIL import Image

import soft_ground

DEFAULT_SEED = 1
SIZE = 256
MACRO_SIZE = 512
LAYERS = ("mud", "sand", "gravel", "rock", "cliff_rock")
# Normal strength: height 0..1 spans this many texel widths of relief when computing slopes.
# Soft layers are built in metres by soft_ground.py at a finer size (a diver stands on them), with a roughness map.
SOFT_LAYERS = {"mud": soft_ground.mud, "sand": soft_ground.sand}
SOFT_SIZE = 1024
# How much a soft layer's true slopes are exaggerated in its normal map.
SOFT_RELIEF = {"mud": 1.5, "sand": 1.0}
NORMAL_STRENGTH = {"mud": 1.0, "sand": 0.8, "gravel": 5.0, "rock": 6.0, "cliff_rock": 8.0}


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


def cellular(rng: np.random.Generator, size: int, cells: int) -> tuple[np.ndarray, np.ndarray]:
    """Periodic Worley noise. Returns (distance to nearest point, distance to second nearest), in cell units."""
    pts = (np.stack(np.meshgrid(np.arange(cells), np.arange(cells), indexing="ij"), -1)
           + rng.random((cells, cells, 2)))
    ys, xs = np.mgrid[0:size, 0:size] * (cells / size)
    d1 = np.full((size, size), 9.0)
    d2 = np.full((size, size), 9.0)
    for oy in (-1, 0, 1):
        for ox in (-1, 0, 1):
            # candidate point for each pixel's own cell neighbourhood, wrapped periodically
            cy = np.floor(ys).astype(int) + oy
            cx = np.floor(xs).astype(int) + ox
            p = pts[cy % cells, cx % cells]
            py = p[..., 0] + (cy - cy % cells)
            px = p[..., 1] + (cx - cx % cells)
            d = np.hypot(ys - py, xs - px)
            closer = d < d1
            d2 = np.where(closer, d1, np.minimum(d2, d))
            d1 = np.where(closer, d, d1)
    return d1, d2


def _norm01(a: np.ndarray) -> np.ndarray:
    lo, hi = float(a.min()), float(a.max())
    return (a - lo) / (hi - lo) if hi > lo else np.full_like(a, 0.5)


def _layer_height(layer: str, rng: np.random.Generator) -> np.ndarray:
    s = SIZE
    if layer == "mud":
        # Soft, low relief: gentle mounds with faint wavy ripples and a trace of grain.
        base = fbm(rng, s, 4, 4)
        warp = fbm(rng, s, 4, 2) * 2.0 - 1.0
        x = np.arange(s)[None, :] / s
        ripples = 0.5 + 0.5 * np.sin(2 * np.pi * (3 * x + 0.5 * warp))
        grain = fbm(rng, s, 64, 2)
        h = 0.55 * base + 0.1 * ripples * fbm(rng, s, 3, 2) + 0.35 * grain
    elif layer == "sand":
        # Fine grain (the dominant term) over faint, low-frequency ripples whose phase is warped on both axes, so
        # they never read as a regular stripe (and do not shimmer at distance).
        grain = fbm(rng, s, 64, 3, 0.6)
        warp = fbm(rng, s, 4, 3) * 2.0 - 1.0
        warp2 = fbm(rng, s, 3, 3) * 2.0 - 1.0
        y = np.arange(s)[:, None] / s
        x = np.arange(s)[None, :] / s
        ripples = 0.5 + 0.5 * np.sin(2 * np.pi * (4 * y + 1 * x + 0.9 * warp + 0.4 * warp2))
        h = 0.6 * grain + 0.1 * ripples + 0.3 * fbm(rng, s, 4, 3)
    elif layer == "gravel":
        # Rounded pebbles: domed cells with dark gaps, grit on top.
        d1, d2 = cellular(rng, s, 14)
        dome = np.sqrt(np.clip(1.0 - np.minimum(d1 / 0.75, 1.0) ** 2, 0, 1))
        gap = np.clip((d2 - d1) * 4.0, 0, 1)
        tone = value_noise(rng, s, 14)
        h = 0.7 * dome * gap * (0.6 + 0.4 * tone) + 0.15 * fbm(rng, s, 48, 3) + 0.15 * fbm(rng, s, 6, 3)
    elif layer == "rock":
        # Broken stone: lumpy ridged relief with a network of cracks.
        lumps = fbm(rng, s, 6, 5, 0.55)
        ridges = fbm(rng, s, 5, 4, 0.5, ridged=True)
        d1, d2 = cellular(rng, s, 7)
        crack = np.clip((d2 - d1) * 6.0, 0, 1)
        h = (0.45 * lumps + 0.3 * ridges) * (0.55 + 0.45 * crack) + 0.25 * fbm(rng, s, 32, 3)
    elif layer == "cliff_rock":
        # Rugged, isotropic rock: steep ridged relief and deep fractures. No strata banding.
        ridges = fbm(rng, s, 4, 5, 0.55, ridged=True)
        warp = fbm(rng, s, 3, 3)
        d1, d2 = cellular(rng, s, 5)
        fracture = np.clip((d2 - d1) * 5.0, 0, 1)
        h = (0.6 * ridges + 0.25 * warp) * (0.45 + 0.55 * fracture) + 0.15 * fbm(rng, s, 24, 4)
    else:
        raise ValueError(layer)
    return _norm01(h)


def macro_variation(rng: np.random.Generator) -> np.ndarray:
    return _norm01(fbm(rng, MACRO_SIZE, 3, 5, 0.55))


def normal_from_height(h: np.ndarray, strength: float) -> np.ndarray:
    """Tangent-space normal (float, unit length) from a periodic height field; +X right, +Y up the image."""
    size = h.shape[0]
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.5 * size / 256.0
    dy = (np.roll(h, 1, axis=0) - np.roll(h, -1, axis=0)) * 0.5 * size / 256.0
    n = np.stack([-dx * strength, -dy * strength, np.ones_like(h) / 4.0], -1)
    return n / np.linalg.norm(n, axis=-1, keepdims=True)


def to_u8(a: np.ndarray) -> np.ndarray:
    return np.clip(np.floor(a * 255.0 + 0.5), 0, 255).astype(np.uint8)


def generate(seed: int = DEFAULT_SEED) -> dict[str, Image.Image]:
    """All textures for a seed, keyed by file stem. Each layer draws from its own stream so layers are independent."""
    out: dict[str, Image.Image] = {}
    for i, layer in enumerate(LAYERS):
        rng = np.random.Generator(np.random.PCG64([seed, i]))
        if layer in SOFT_LAYERS:
            maps = SOFT_LAYERS[layer](rng, SOFT_SIZE)
            out[f"{layer}_detail"] = Image.fromarray(to_u8(maps.detail), "L")
            n = soft_ground.normal_from_height_m(maps.height_m, SOFT_RELIEF[layer])
            out[f"{layer}_normal"] = Image.fromarray(to_u8(n * 0.5 + 0.5), "RGB")
            out[f"{layer}_roughness"] = Image.fromarray(to_u8(maps.roughness), "L")
            continue
        h = _layer_height(layer, rng)
        out[f"{layer}_detail"] = Image.fromarray(to_u8(h), "L")
        n = normal_from_height(h, NORMAL_STRENGTH[layer])
        out[f"{layer}_normal"] = Image.fromarray(to_u8(n * 0.5 + 0.5), "RGB")
    rng = np.random.Generator(np.random.PCG64([seed, len(LAYERS)]))
    out["macro_variation"] = Image.fromarray(to_u8(macro_variation(rng)), "L")
    return out


def write(out_dir: Path, seed: int = DEFAULT_SEED) -> list[Path]:
    out_dir.mkdir(parents=True, exist_ok=True)
    paths = []
    for stem, img in generate(seed).items():
        surface = stem.removesuffix("_detail").removesuffix("_normal").removesuffix("_roughness")  # one folder per surface
        (out_dir / surface).mkdir(parents=True, exist_ok=True)
        p = out_dir / surface / f"{stem}.png"
        img.save(p, format="PNG", optimize=True)  # no metadata: PIL writes none by default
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
