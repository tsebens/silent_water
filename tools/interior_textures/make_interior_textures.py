"""Generate the sub interior's tileable surface textures.

    uv run make_interior_textures.py [--seed N] [--out DIR]     # default seed 1, assets/palette/textures

(run it from tools/interior_textures with `uv run make_interior_textures.py` to use that folder's pyproject.)

Eight surfaces (SURFACES), each in two states: intact, and `<surface>_worn`, the polished metal showing where the
paint has been rubbed away (smoother and shinier, for the shader to blend toward). For each state, three maps:
    <name>_detail.png     256 x 256, 8-bit greyscale: relief (0.5 = neutral height)
    <name>_normal.png     256 x 256, 8-bit RGB tangent-space normal (OpenGL, +Y up), encoded n * 0.5 + 0.5
    <name>_roughness.png  256 x 256, 8-bit greyscale roughness (0 = mirror, 1 = matte)

Textures are greyscale or normals only: colour comes from the palette. Every texture tiles seamlessly: all noise,
seams and scratches are periodic on the texture size. Deterministic: the same seed gives the same bytes (numpy's
PCG64 stream plus plain float arithmetic; no FFT, no threads). The sub is worn but well kept: scratches, scuffs and
smooth wear only. No rust, grime or missing parts appear in any map.
"""
from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from PIL import Image

DEFAULT_SEED = 1
SIZE = 256
SURFACES = ("hull_plate", "tread_plate", "dark_paint", "matte_panel", "vinyl", "powder_coat", "orange_paint",
            "default_metal")
# Normal strength: height 0..1 spans this many texel widths of relief when computing slopes.
NORMAL_STRENGTH = {"hull_plate": 4.0, "tread_plate": 7.0, "dark_paint": 2.0, "matte_panel": 2.5, "vinyl": 4.0,
                   "powder_coat": 3.0, "orange_paint": 2.0, "default_metal": 1.8}
# Base roughness of the intact paint, and how far the relief moves it.
BASE_ROUGHNESS = {"hull_plate": 0.55, "tread_plate": 0.6, "dark_paint": 0.62, "matte_panel": 0.82, "vinyl": 0.52,
                  "powder_coat": 0.72, "orange_paint": 0.45, "default_metal": 0.4}
# Fine scratches per surface (count of segments) in the intact state.
SCRATCHES = {"hull_plate": 22, "tread_plate": 14, "dark_paint": 14, "matte_panel": 10, "vinyl": 0,
             "powder_coat": 12, "orange_paint": 34, "default_metal": 8}
WORN_ROUGHNESS = 0.2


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


def fbm(rng: np.random.Generator, size: int, cells: int, octaves: int, gain: float = 0.5) -> np.ndarray:
    """Fractal sum of periodic value noise, normalised to 0..1."""
    total = np.zeros((size, size))
    amp, norm = 1.0, 0.0
    for _ in range(octaves):
        total += amp * value_noise(rng, size, cells)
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


def _blur(a: np.ndarray, passes: int = 1) -> np.ndarray:
    """Periodic 3x3 binomial blur."""
    for _ in range(passes):
        a = (np.roll(a, 1, 0) + 2 * a + np.roll(a, -1, 0)) / 4.0
        a = (np.roll(a, 1, 1) + 2 * a + np.roll(a, -1, 1)) / 4.0
    return a


def scratches(rng: np.random.Generator, count: int, length: tuple[float, float] = (14.0, 60.0),
              dominant: float | None = None) -> np.ndarray:
    """A 0..1 mask of fine one-pixel scratches, wrapping around the tile edges. Mostly one rough direction
    (hands and tools drag the same way), with some scatter."""
    mask = np.zeros((SIZE, SIZE))
    for _ in range(count):
        x0, y0 = rng.random(2) * SIZE
        if dominant is None or rng.random() < 0.3:
            ang = rng.random() * np.pi
        else:
            ang = dominant + (rng.random() - 0.5) * 0.35
        ln = length[0] + rng.random() * (length[1] - length[0])
        depth = 0.4 + 0.6 * rng.random()
        n = int(ln * 2)
        t = np.linspace(0.0, ln, n)
        xs = np.floor(x0 + np.cos(ang) * t).astype(int) % SIZE
        ys = np.floor(y0 + np.sin(ang) * t).astype(int) % SIZE
        fade = np.sin(np.linspace(0.0, np.pi, n)) ** 0.5  # taper at both ends
        np.maximum.at(mask, (ys, xs), depth * fade)
    return mask


def _bars(rng: np.random.Generator, cells: int) -> np.ndarray:
    """Non-slip tread: raised rounded bars at +-45 degrees, alternating across a staggered grid. Range 0..1."""
    ys, xs = np.mgrid[0:SIZE, 0:SIZE] * (cells / SIZE)
    iy, ix = np.floor(ys).astype(int), np.floor(xs).astype(int)
    u, v = xs - ix - 0.5, ys - iy - 0.5
    sign = np.where((ix + iy) % 2 == 0, 1.0, -1.0)
    along = (u + sign * v) * 0.7071
    across = (u - sign * v) * 0.7071
    # capsule: half-length 0.36, half-width 0.11
    da = np.maximum(np.abs(along) - 0.25, 0.0)
    dist = np.hypot(da, across)
    bar = np.clip(1.0 - dist / 0.13, 0.0, 1.0)
    bar = _smooth(np.minimum(bar * 2.0, 1.0))
    tone = value_noise(rng, SIZE, cells)  # slight height variation bar to bar
    return bar * (0.85 + 0.15 * tone)


def _intact_height(surface: str, rng: np.random.Generator) -> np.ndarray:
    s = SIZE
    if surface == "hull_plate":
        # Painted steel plate: 2 x 2 plates per tile, shallow seams, gentle orange peel.
        coord = (np.arange(s) + 0.5) / s * 2.0 + 0.5  # seams sit mid-tile, away from the wrap edge
        edge = np.abs((coord % 1.0) - 0.5)  # 0.5 at the seam
        seam1d = np.clip((edge - 0.485) / 0.015, 0.0, 1.0)
        seam = np.maximum(seam1d[:, None], seam1d[None, :])
        peel = fbm(rng, s, 12, 3)
        h = 0.5 + 0.1 * (peel - 0.5) - 0.3 * seam
    elif surface == "tread_plate":
        bars = _bars(rng, 8)
        h = 0.3 + 0.55 * bars + 0.04 * fbm(rng, s, 16, 3)
    elif surface == "dark_paint":
        h = 0.5 + 0.18 * (fbm(rng, s, 24, 3) - 0.5) + 0.05 * (fbm(rng, s, 6, 2) - 0.5)
    elif surface == "matte_panel":
        h = 0.5 + 0.22 * (fbm(rng, s, 64, 2, 0.6) - 0.5) + 0.08 * (fbm(rng, s, 8, 3) - 0.5)
    elif surface == "vinyl":
        # Fine pebbled grain with shallow creases where it is sat on.
        d1, d2 = cellular(rng, s, 40)
        pebble = np.sqrt(np.clip(1.0 - np.minimum(d1 / 0.8, 1.0) ** 2, 0, 1))
        gap = np.clip((d2 - d1) * 5.0, 0, 1)
        creases = np.abs(fbm(rng, s, 3, 2) * 2.0 - 1.0)
        crease = 1.0 - np.clip(creases * 8.0, 0.0, 1.0)
        h = 0.4 + 0.25 * pebble * gap - 0.2 * crease
    elif surface == "powder_coat":
        # Fine stipple, like textured rubber or powder coat.
        d1, _ = cellular(rng, s, 64)
        stipple = np.sqrt(np.clip(1.0 - np.minimum(d1 / 0.6, 1.0) ** 2, 0, 1))
        h = 0.4 + 0.3 * stipple + 0.06 * (fbm(rng, s, 6, 2) - 0.5)
    elif surface == "orange_paint":
        # Smooth gloss paint, faint orange peel.
        h = 0.5 + 0.08 * (fbm(rng, s, 20, 3) - 0.5) + 0.03 * (fbm(rng, s, 4, 2) - 0.5)
    elif surface == "default_metal":
        # Satin painted metal, the interior's default: very low relief, mostly smooth, a faint broad swell and a
        # little fine grain (the control wings' amount, not the gravel of dark_paint or vinyl).
        h = 0.5 + 0.13 * (fbm(rng, s, 16, 3) - 0.5) + 0.05 * (fbm(rng, s, 4, 2) - 0.5)
    else:
        raise ValueError(surface)
    return h


def _intact(surface: str, rng: np.random.Generator) -> tuple[np.ndarray, np.ndarray]:
    """(height 0..1, roughness 0..1) of the intact paint."""
    h = _intact_height(surface, rng)
    n = SCRATCHES[surface]
    if n:
        sc = _blur(scratches(rng, n, dominant=0.4), 1) * 2.0
        sc = np.clip(sc, 0.0, 1.0)
        h = h - 0.12 * sc
    else:
        sc = np.zeros_like(h)
    rough = BASE_ROUGHNESS[surface] + 0.25 * (h - 0.5) + 0.12 * (fbm(rng, SIZE, 5, 3) - 0.5)
    # a scuff or scratch is a touch shinier than the paint around it (it is smoother, not rougher)
    rough = rough - 0.1 * sc
    return np.clip(h, 0.0, 1.0), np.clip(rough, 0.05, 0.98)


def _worn(surface: str, intact_h: np.ndarray, rng: np.random.Generator) -> tuple[np.ndarray, np.ndarray]:
    """Polished metal: the intact relief smoothed to a fraction of its depth, with fine brushing along the
    direction of use. Smoother and shinier than the paint."""
    soft = _blur(intact_h, 3)
    h = 0.5 + 0.35 * (soft - soft.mean())
    # fine directional brushing: stretched noise along x
    brush = value_noise(rng, SIZE, 128)
    brush = (brush + np.roll(brush, 1, 1) + np.roll(brush, -1, 1) + np.roll(brush, 2, 1) + np.roll(brush, -2, 1)) / 5.0
    h = h + 0.05 * (brush - 0.5)
    sc = np.clip(_blur(scratches(rng, 16, length=(20.0, 80.0), dominant=0.4), 1) * 2.0, 0.0, 1.0)
    h = h - 0.06 * sc
    rough = WORN_ROUGHNESS + 0.08 * (fbm(rng, SIZE, 6, 3) - 0.5) + 0.12 * sc + 0.05 * (brush - 0.5)
    return np.clip(h, 0.0, 1.0), np.clip(rough, 0.04, 0.5)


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
    """All textures for a seed, keyed by file stem. Each surface draws from its own stream."""
    out: dict[str, Image.Image] = {}
    for i, surface in enumerate(SURFACES):
        rng = np.random.Generator(np.random.PCG64([seed, i]))
        h, r = _intact(surface, rng)
        wh, wr = _worn(surface, h, rng)
        # the worn variant's relief is much shallower, so its normals use a gentler strength
        for name, height, rough, strength in ((surface, h, r, NORMAL_STRENGTH[surface]),
                                              (surface + "_worn", wh, wr, NORMAL_STRENGTH[surface] * 0.6)):
            out[f"{name}_detail"] = Image.fromarray(to_u8(height), "L")
            out[f"{name}_normal"] = Image.fromarray(to_u8(normal_from_height(height, strength) * 0.5 + 0.5), "RGB")
            out[f"{name}_roughness"] = Image.fromarray(to_u8(rough), "L")
    return out


def write(out_dir: Path, seed: int = DEFAULT_SEED) -> list[Path]:
    """Write every texture to `out_dir/<surface>/<stem>.png`; a surface's `_worn` maps sit beside its intact ones."""
    paths = []
    for stem, img in generate(seed).items():
        surface = next(s for s in SURFACES if stem.startswith(s))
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
