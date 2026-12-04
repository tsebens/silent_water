"""Generate the organic texture families: tileable, greyscale maps for creatures and plants.

    uv run make_organic_textures.py [--seed N] [--out DIR]     # default seed 1, assets/palette/textures

(run it from tools/organic_textures.)

One height field per family yields every map, so they line up:
    <family>/<family>_detail.png      greyscale relief (0.5 = neutral); the height field itself
    <family>/<family>_normal.png      RGB tangent-space normal (OpenGL, +Y up), derived from the height, n * 0.5 + 0.5
    <family>/<family>_roughness.png   greyscale, 0 = glossy, 1 = rough
    <family>/<family>_mask.png        greyscale pattern mask (1 on the feature: scale body, pore, plate; 0 in the seams)

Families: scales, smooth_skin, shell, gelatinous, porous, fibrous, spotted_glow, spiny.
Scales and fibrous are authored with their direction along the texture's +V axis (down the image) so the orientation
arc can rotate them. Textures are greyscale (the normal map aside): colour comes from the palette.
Every map tiles seamlessly: all noise is periodic on the texture size. Deterministic: the same seed gives the same
bytes (numpy's PCG64 stream plus plain float arithmetic; no FFT, no threads).
"""
from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from PIL import Image

DEFAULT_SEED = 1
FAMILIES = ("scales", "smooth_skin", "shell", "gelatinous", "porous", "fibrous", "spotted_glow", "spiny")
DIRECTIONAL = ("fibrous",)  # direction along +V; scales too, but its plates are not a stripe pattern
SIZES = {"scales": 256, "smooth_skin": 256, "shell": 512, "gelatinous": 256, "porous": 256, "fibrous": 256,
         "spotted_glow": 256, "spiny": 256}
# Normal strength: how steep the relief reads (see normal_from_height).
NORMAL_STRENGTH = {"scales": 6.0, "smooth_skin": 2.5, "shell": 5.0, "gelatinous": 1.0, "porous": 5.0, "fibrous": 3.0,
                   "spotted_glow": 0.8, "spiny": 5.0}
KINDS = ("detail", "normal", "roughness", "mask")


# ---------------------------------------------------------------- shared core

def _smooth(t: np.ndarray) -> np.ndarray:
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


def value_noise(rng: np.random.Generator, size: int, cells: int, cells_y: int | None = None) -> np.ndarray:
    """Periodic value noise on a lattice of `cells` columns by `cells_y` rows (default square), sampled at size x size.
    Range 0..1. Fewer rows than columns stretches the features along V (down the image)."""
    cy = cells if cells_y is None else cells_y
    lattice = rng.random((cy, cells))
    coord_x = np.arange(size) * (cells / size)
    coord_y = np.arange(size) * (cy / size)
    x0 = np.floor(coord_x).astype(int)
    y0 = np.floor(coord_y).astype(int)
    fx = _smooth(coord_x - x0)[None, :]
    fy = _smooth(coord_y - y0)[:, None]
    x0 %= cells
    y0 %= cy
    x1 = (x0 + 1) % cells
    y1 = (y0 + 1) % cy
    a = lattice[np.ix_(y0, x0)]
    b = lattice[np.ix_(y0, x1)]
    c = lattice[np.ix_(y1, x0)]
    d = lattice[np.ix_(y1, x1)]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def fbm(rng: np.random.Generator, size: int, cells: int, octaves: int, gain: float = 0.5,
        ridged: bool = False) -> np.ndarray:
    """Fractal sum of periodic value noise, normalised to 0..1. `ridged` folds each octave into sharp crests."""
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


def ridge(a: np.ndarray, sharpness: float = 1.0) -> np.ndarray:
    """Fold a 0..1 field into crests along its 0.5 contour (1 on the contour, 0 far from it)."""
    return np.clip(1.0 - np.abs(a * 2.0 - 1.0) * sharpness, 0.0, 1.0)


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


def norm01(a: np.ndarray) -> np.ndarray:
    lo, hi = float(a.min()), float(a.max())
    return (a - lo) / (hi - lo) if hi > lo else np.full_like(a, 0.5)


def normal_from_height(h: np.ndarray, strength: float) -> np.ndarray:
    """Tangent-space normal (float, unit length) from a periodic height field; +X right, +Y up the image.

    Central differences with wraparound, so the slope is exactly the field's gradient and the edges tile."""
    size = h.shape[0]
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.5 * size / 256.0
    dy = (np.roll(h, 1, axis=0) - np.roll(h, -1, axis=0)) * 0.5 * size / 256.0
    n = np.stack([-dx * strength, -dy * strength, np.ones_like(h) / 4.0], -1)
    return n / np.linalg.norm(n, axis=-1, keepdims=True)


def to_u8(a: np.ndarray) -> np.ndarray:
    return np.clip(np.floor(a * 255.0 + 0.5), 0, 255).astype(np.uint8)


# ---------------------------------------------------------------- families
# Each returns (height 0..1, mask 0..1, roughness 0..1) from one pattern field.

def _scales(rng: np.random.Generator, s: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Overlapping fish scales: a staggered grid of rounded plates, each rising toward its free (lower) edge."""
    n = 12  # scales per tile edge (even, so the stagger tiles)
    ys, xs = np.mgrid[0:s, 0:s] * (n / s) + 0.3  # offset so no scale edge sits on the tile edge
    tone = rng.random((n, n))
    best = np.full((s, s), 9.0)
    ly = np.zeros((s, s))
    lx = np.zeros((s, s))
    ti = np.zeros((s, s))
    for oy in (-1, 0, 1, 2):
        for ox in (-1, 0, 1):
            ry = np.floor(ys).astype(int) + oy
            cx = np.floor(xs - 0.5 * (ry % 2)).astype(int) + ox
            cy_c = ry + 0.5
            cx_c = cx + 0.5 + 0.5 * (ry % 2)
            dy, dx = ys - cy_c, xs - cx_c
            d = np.hypot(dy * 0.8, dx)
            closer = d < best
            best = np.where(closer, d, best)
            ly = np.where(closer, dy, ly)
            lx = np.where(closer, dx, lx)
            ti = np.where(closer, tone[ry % n, cx % n], ti)
    r = np.clip(best / 0.62, 0.0, 1.0)
    dome = np.sqrt(np.clip(1.0 - r ** 2, 0, 1))
    # each scale overlaps the one below it: highest at its lower rim, then a sharp step down to the next row
    lip = _smooth(np.clip(0.5 + ly / 1.0, 0, 1))
    body = (0.35 * dome + 0.65 * lip * dome ** 0.5)
    h = norm01(body * (0.85 + 0.15 * ti) + 0.06 * fbm(rng, s, 48, 3))
    mask = np.clip((0.46 + 0.08 * ti - best) * 8.0, 0.0, 1.0)  # each scale a little different in size
    rough = 0.35 + 0.35 * (1.0 - dome) + 0.12 * (1.0 - mask)
    return h, mask, np.clip(rough, 0, 1)


def _smooth_skin(rng: np.random.Generator, s: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Smooth skin: broad soft undulation, fine wrinkles along a warped contour, and sparse small pores."""
    swell = fbm(rng, s, 3, 3, 0.45)
    warp = fbm(rng, s, 4, 3)
    wrinkle = ridge((fbm(rng, s, 6, 2) + 0.25 * (warp - 0.5)) % 1.0, 1.0) ** 2
    d1, _ = cellular(rng, s, 40)
    pore = np.clip(1.0 - d1 / 0.22, 0.0, 1.0) * (value_noise(rng, s, 20) > 0.55)
    h = norm01(0.7 * swell + 0.18 * wrinkle + 0.12 * fbm(rng, s, 64, 2) - 0.25 * pore)
    mask = np.clip(pore * 3.0, 0.0, 1.0)
    rough = 0.25 + 0.2 * (1.0 - swell) + 0.25 * wrinkle + 0.3 * mask
    return h, mask, np.clip(rough, 0, 1)


def _shell(rng: np.random.Generator, s: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Shell and carapace: large plates (scutes) with raised growth rings, sutures between, and fine pitting."""
    d1, d2 = cellular(rng, s, 5)
    warp = fbm(rng, s, 6, 3)
    rings = 0.5 + 0.5 * np.sin(2 * np.pi * (5.0 * d1 + 1.2 * warp))
    seam = np.clip((d2 - d1) * 7.0, 0.0, 1.0)
    plate = np.clip(1.0 - d1 / 0.75, 0.0, 1.0)
    pit = fbm(rng, s, 96, 2, 0.6)
    h = norm01(seam * (0.45 + 0.3 * plate + 0.17 * rings + 0.08 * pit) + 0.0 * rings)
    mask = _smooth(seam)
    rough = 0.3 + 0.25 * (1.0 - seam) + 0.2 * rings * seam + 0.1 * pit
    return h, mask, np.clip(rough, 0, 1)


def _gelatinous(rng: np.random.Generator, s: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Gelatinous: very low relief, soft streaks radiating from a few centres, faint veins, and a spot/streak mask."""
    n = 3
    ys, xs = np.mgrid[0:s, 0:s] * (n / s)
    d1, _ = cellular(rng, s, n)
    # angle to the nearest centre is not periodic-safe on its own; streaks come from a warped sine of the distance
    warp = fbm(rng, s, 4, 3)
    streak = 0.5 + 0.5 * np.sin(2 * np.pi * (3.0 * d1 + 2.0 * warp))
    vein = ridge(fbm(rng, s, 5, 3), 1.0) ** 3
    soft = fbm(rng, s, 3, 3, 0.45)
    h = norm01(0.55 * soft + 0.25 * streak * (1.0 - np.clip(d1, 0, 1) * 0.5) + 0.2 * vein)
    mask = _smooth(norm01(0.6 * streak + 0.4 * (1.0 - np.clip(d1 / 0.6, 0, 1))))
    rough = 0.05 + 0.5 * (1.0 - soft) + 0.2 * vein
    return h, mask, np.clip(rough, 0, 1)


def _porous(rng: np.random.Generator, s: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Porous: sunken pores and corallite cups on raised polyp rims, with a dappled mask."""
    d1, d2 = cellular(rng, s, 22)
    cup = np.clip(1.0 - d1 / 0.3, 0.0, 1.0)            # the pore itself
    rim = np.clip(1.0 - np.abs(d1 - 0.34) / 0.12, 0.0, 1.0)  # raised ring round it
    web = np.clip((d2 - d1) * 4.0, 0.0, 1.0)           # skeleton between polyps
    dapple = fbm(rng, s, 6, 3)
    h = norm01(0.45 * web + 0.35 * rim + 0.15 * dapple + 0.1 * fbm(rng, s, 64, 2) - 0.55 * cup ** 1.5)
    mask = _smooth(np.clip((dapple - 0.3) * 3.0, 0, 1)) * (0.35 + 0.65 * np.clip(rim + cup * 0.5, 0, 1))
    rough = 0.45 + 0.3 * web + 0.2 * (1.0 - cup)
    return h, mask, np.clip(rough, 0, 1)


def _fibrous(rng: np.random.Generator, s: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Fibrous: veins and striations running along +V (down the image), a slow ruffle, and lighter veins as the mask."""
    wob = fbm(rng, s, 4, 3)
    # stretched lattices: many columns, few rows, so every feature is a long strand along V
    fine = value_noise(rng, s, 64, 4) * 0.6 + value_noise(rng, s, 32, 3) * 0.4
    strand = ridge(value_noise(rng, s, 24, 2) * 0.8 + 0.2 * value_noise(rng, s, 48, 4), 1.0) ** 2
    ruffle = 0.5 + 0.5 * np.sin(2 * np.pi * (4.0 * np.arange(s)[None, :] / s + 0.6 * wob))
    h = norm01(0.4 * fine + 0.35 * strand + 0.15 * ruffle + 0.1 * value_noise(rng, s, 96, 8))
    mask = _smooth(np.clip((strand - 0.35) * 2.2, 0.0, 1.0))
    rough = 0.4 + 0.25 * (1.0 - fine) + 0.2 * mask
    return h, mask, np.clip(rough, 0, 1)


def _spotted_glow(rng: np.random.Generator, s: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Spotted glow: photophore dots as the mask, almost no relief (a faint dome under each dot)."""
    d1, _ = cellular(rng, s, 14)
    on = value_noise(rng, s, 7) > 0.4  # photophores only on part of the cells
    dot = np.clip((0.2 - d1) / 0.06, 0.0, 1.0) * on
    soft = fbm(rng, s, 4, 3, 0.45)
    h = norm01(0.7 * soft + 0.3 * _smooth(np.clip(dot, 0, 1)))
    mask = dot
    rough = 0.35 + 0.3 * (1.0 - soft) - 0.2 * dot
    return h, mask, np.clip(rough, 0, 1)


def _spiny(rng: np.random.Generator, s: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Spiny and nodular: tubercles of varied size over a bumpy base; the mask is the lightened tips."""
    d1, _ = cellular(rng, s, 16)
    size = value_noise(rng, s, 16)  # lattice-aligned variation in tubercle size
    radius = 0.28 + 0.2 * size
    cone = np.clip(1.0 - d1 / radius, 0.0, 1.0)
    bump = fbm(rng, s, 8, 3)
    h = norm01(0.75 * cone ** 0.8 + 0.25 * bump)
    mask = _smooth(np.clip((cone - 0.55) * 3.0, 0.0, 1.0))
    rough = 0.45 + 0.3 * (1.0 - cone) - 0.15 * mask
    return h, mask, np.clip(rough, 0, 1)


_BUILDERS = {"scales": _scales, "smooth_skin": _smooth_skin, "shell": _shell, "gelatinous": _gelatinous,
             "porous": _porous, "fibrous": _fibrous, "spotted_glow": _spotted_glow, "spiny": _spiny}


def family_fields(family: str, seed: int = DEFAULT_SEED) -> dict[str, np.ndarray]:
    """Float fields for one family: height, mask, roughness (each 0..1) and the unit normal. Streams are per family."""
    rng = np.random.Generator(np.random.PCG64([seed, FAMILIES.index(family)]))
    h, mask, rough = _BUILDERS[family](rng, SIZES[family])
    return {"height": h, "mask": mask, "roughness": rough, "normal": normal_from_height(h, NORMAL_STRENGTH[family])}


def generate(seed: int = DEFAULT_SEED) -> dict[str, Image.Image]:
    """All textures for a seed, keyed by '<family>/<family>_<kind>'."""
    out: dict[str, Image.Image] = {}
    for fam in FAMILIES:
        f = family_fields(fam, seed)
        out[f"{fam}/{fam}_detail"] = Image.fromarray(to_u8(f["height"]), "L")
        out[f"{fam}/{fam}_normal"] = Image.fromarray(to_u8(f["normal"] * 0.5 + 0.5), "RGB")
        out[f"{fam}/{fam}_roughness"] = Image.fromarray(to_u8(f["roughness"]), "L")
        out[f"{fam}/{fam}_mask"] = Image.fromarray(to_u8(f["mask"]), "L")
    return out


def write(out_dir: Path, seed: int = DEFAULT_SEED) -> list[Path]:
    paths = []
    for stem, img in generate(seed).items():
        p = out_dir / f"{stem}.png"
        p.parent.mkdir(parents=True, exist_ok=True)
        img.save(p, format="PNG", optimize=True)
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
