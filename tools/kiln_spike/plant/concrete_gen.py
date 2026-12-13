"""Generated concrete surfaces for the power plant's look trial (#2373): tileable PBR sets, one tile = TILE_M metres.

Writes assets/palette/textures/concrete_<kind>/concrete_<kind>_{albedo.jpg, normal.png, roughness.jpg, height.jpg} and source.json:
  cast       clean smooth cast concrete: formwork undulation, cement-cream mottling, clustered bugholes
  board      board-marked concrete: 125 mm planks with grain imprint, staggered ends, grout fins at the seams
  aggregate  worn concrete with the stones exposed (edges and corners worn back by the current)
  spalled    broken concrete: a terraced fracture surface through the aggregate, lighter than the weathered face,
             rust where a bar shows
  panel      cast against large steel form panels: joint fins, plugged form-tie cones (the walls' face)
  pitted     a weathered face: pits, pinholes and sand where the cement skin has eroded (flat faces wear this way)
  silt       an overlay, not a structure: silt drifts and a slick biofilm, with a few hard-fouling cones

Recipes after the research for #2373 (albedo ranges from PBR charts; bughole sizes after ACI 347). Every noise is
periodic on the tile (spectral synthesis, toroidal Worley), so the sets tile with no seams. Normals are OpenGL style
(green up), which Godot expects. Height is metres, stored 0..1 over HEIGHT_RANGE_M in height.jpg.

python3 tools/kiln_spike/plant/concrete_gen.py [--size 1024] [--only cast,board]
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

TILE_M = 2.0
HEIGHT_RANGE_M = 0.03          # height.jpg spans 30 mm
ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / "assets/palette/textures"


# ---------------------------------------------------------------- periodic noise

class Noise:
    def __init__(self, n: int, seed: int):
        self.n = n
        self.rng = np.random.default_rng(seed)

    def band(self, f_lo: float, f_hi: float, beta: float = 2.0, stretch: tuple[float, float] = (1.0, 1.0)) -> np.ndarray:
        """Spectral fbm: white noise shaped by 1/f^beta between f_lo and f_hi cycles per tile, normalised to unit std.
        `stretch` (sx, sy) squeezes the spectrum so features run long along an axis (wood grain, streaks)."""
        n = self.n
        fy = np.fft.fftfreq(n)[:, None] * n * stretch[1]
        fx = (np.fft.rfftfreq(n) * n)[None, :] * stretch[0]
        fr = np.sqrt(fx ** 2 + fy ** 2)
        w = self.rng.normal(size=(n, n // 2 + 1)) + 1j * self.rng.normal(size=(n, n // 2 + 1))
        amp = np.where((fr >= f_lo) & (fr <= f_hi), 1.0 / np.maximum(fr, 1e-6) ** (beta / 2), 0.0)
        # soft edges on the band so it does not ring
        amp *= np.clip((fr - f_lo * 0.7) / (f_lo * 0.3 + 1e-6), 0, 1) * np.clip((f_hi * 1.3 - fr) / (f_hi * 0.3), 0, 1)
        out = np.fft.irfft2(w * amp, s=(n, n))
        return (out - out.mean()) / (out.std() + 1e-12)

    def worley(self, cells: int, jitter: float = 0.9):
        """Toroidal Worley over a cells x cells grid of jittered points: F1, F2 (in cell units) and the id of the
        nearest point (0..cells^2-1)."""
        n = self.n
        pts = self.rng.random((cells, cells, 2)) * jitter + (1 - jitter) / 2
        u = (np.arange(n) + 0.5) / n * cells
        X, Y = np.meshgrid(u, u)
        cx, cy = np.floor(X).astype(int), np.floor(Y).astype(int)
        f1 = np.full((n, n), 9.0); f2 = np.full((n, n), 9.0); idn = np.zeros((n, n), int)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                gx, gy = cx + dx, cy + dy
                wx, wy = gx % cells, gy % cells
                p = pts[wy, wx]
                d = np.hypot(gx + p[..., 0] - X, gy + p[..., 1] - Y)
                closer = d < f1
                f2 = np.where(closer, f1, np.minimum(f2, d))
                idn = np.where(closer, wy * cells + wx, idn)
                f1 = np.where(closer, d, f1)
        return f1, f2, idn


def smooth(e0: float, e1: float, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def to_srgb(lin: np.ndarray) -> np.ndarray:
    lin = np.clip(lin, 0, 1)
    return np.where(lin <= 0.0031308, lin * 12.92, 1.055 * lin ** (1 / 2.4) - 0.055)


def normal_from_height(h_m: np.ndarray, strength: float) -> np.ndarray:
    n = h_m.shape[0]
    t = TILE_M / n
    dx = (np.roll(h_m, -1, 1) - np.roll(h_m, 1, 1)) / (2 * t)
    dy = (np.roll(h_m, -1, 0) - np.roll(h_m, 1, 0)) / (2 * t)
    v = np.stack([-strength * dx, strength * dy, np.ones_like(h_m)], -1)   # rows run down, OpenGL +Y up: +dy
    v /= np.linalg.norm(v, axis=-1, keepdims=True)
    return v * 0.5 + 0.5


def tint(base_lin: float, rgb_bias=(1.0, 1.0, 1.0)) -> np.ndarray:
    return np.array(rgb_bias) * base_lin


# ---------------------------------------------------------------- the kinds

def bugholes(nz: Noise, per_m2: float, cluster: np.ndarray):
    """Round pits 2-15 mm across, 1-5 mm deep, gathered by a cluster mask. Returns (depth m >= 0, mask 0..1)."""
    cells = int(np.sqrt(per_m2 * TILE_M * TILE_M))
    f1, _, idn = nz.worley(cells)
    cell_m = TILE_M / cells
    r_rand = np.random.default_rng(nz.rng.integers(1 << 30)).random(cells * cells)
    radius_m = (0.001 + 0.0065 * r_rand ** 2)[idn]
    keep = (np.random.default_rng(nz.rng.integers(1 << 30)).random(cells * cells))[idn] < cluster
    d = f1 * cell_m
    pit = np.where(keep, smooth(1.0, 0.55, d / radius_m), 0.0)
    depth = pit * (0.001 + radius_m * 0.35)
    return depth, pit


def cast(nz: Noise):
    undul = nz.band(2, 4, 2.2) * 0.0003
    grain = nz.band(40, 120, 1.0) * 0.00008
    cluster = smooth(0.2, 1.4, nz.band(1, 3, 2.0)) * 0.9 + 0.05
    pit_d, pit = bugholes(nz, 200, cluster)
    h = undul + grain - pit_d
    mott = nz.band(1, 3, 2.0) * 0.08 + nz.band(8, 15, 1.5) * 0.04 + nz.band(60, 200, 0.5) * 0.03 + nz.band(250, 512, 0.0) * 0.04
    lin = 0.33 * (1 + mott)
    lin = lin * (1 - 0.22 * pit)
    alb = lin[..., None] * np.array([1.01, 1.0, 0.975])
    rough = 0.80 + nz.band(10, 60, 1.0) * 0.03 + 0.15 * pit
    return alb, h, rough, 0.8


def board(nz: Noise):
    n = nz.n
    boards = 16                                   # 125 mm planks on a 2 m tile
    v = (np.arange(n) + 0.5) / n * boards
    row = np.floor(v).astype(int)
    fy = v - row
    rr = np.random.default_rng(nz.rng.integers(1 << 30))
    offs = rr.normal(size=boards) * 0.0008          # per-board height offset
    shade = rr.normal(size=boards) * 0.035          # per-board albedo
    ends = rr.integers(0, 4, size=boards) / 4.0     # each board's end, staggered; one butt joint per board per tile
    u = (np.arange(n) + 0.5) / n
    U, R = np.meshgrid(u, row)
    _, FY = np.meshgrid(u, fy)
    du = np.abs(((U - ends[R]) + 0.5) % 1.0 - 0.5) * TILE_M          # metres to this board's butt joint
    grain = nz.band(4, 120, 1.6, stretch=(30.0, 1.0)) * 0.00018     # long along the board (x)
    seam_d = np.minimum(FY, 1 - FY) * TILE_M / boards                 # metres to a seam
    fin = smooth(0.003, 0.0, seam_d) * 0.0015 * (0.6 + 0.4 * smooth(-1, 1, nz.band(6, 20, 1.5)))
    joint = smooth(0.004, 0.0, du) * -0.0008
    h = offs[R] + grain + fin + joint + nz.band(2, 4, 2.2) * 0.0002
    cluster = 0.15 + 0.7 * smooth(0.012, 0.0, seam_d)
    pit_d, pit = bugholes(nz, 150, cluster)
    h = h - pit_d
    lin = 0.31 * (1 + shade[R] + nz.band(1, 3, 2.0) * 0.07 + nz.band(60, 200, 0.5) * 0.025 + grain / 0.00018 * 0.012)
    lin = lin * (1 - 0.10 * smooth(0.003, 0.0, seam_d)) * (1 - 0.22 * pit)
    alb = lin[..., None] * np.array([1.01, 1.0, 0.975])
    rough = 0.82 + 0.05 * smooth(0.003, 0.0, seam_d) + 0.13 * pit + nz.band(10, 60, 1.0) * 0.03
    return alb, h, rough, 0.8


def stones(nz: Noise, cells: int):
    f1, f2, idn = nz.worley(cells, jitter=0.85)
    cell_m = TILE_M / cells
    rr = np.random.default_rng(nz.rng.integers(1 << 30))
    k = cells * cells
    size = (0.25 + 0.4 * rr.random(k) ** 1.5)            # stone radius as a fraction of its cell
    dome = smooth(size[idn], size[idn] * 0.35, f1) * (1 - smooth(0.0, 0.08, f2 - f1) * 0)
    dome = np.sqrt(np.clip(dome, 0, 1))
    kind = rr.random(k)
    lin = np.where(kind < 0.5, 0.28 + 0.2 * rr.random(k),                  # grey granite
                   np.where(kind < 0.85, 0.30 + 0.2 * rr.random(k), 0.09 + 0.03 * rr.random(k)))  # tan, basalt
    warm = np.where((kind >= 0.5) & (kind < 0.85), 1.0, 0.0)
    col = np.stack([lin * (1 + 0.08 * warm), lin * (1 + 0.02 * warm), lin * (1 - 0.06 * warm)], -1)
    return dome, col[idn], cell_m


def aggregate(nz: Noise):
    d1, c1, m1 = stones(nz, 70)       # ~29 mm cells: 7-19 mm stones
    d2, c2, m2 = stones(nz, 160)      # ~12 mm cells: grit
    matrix_h = nz.band(20, 150, 1.0) * 0.0004 - 0.001
    h1 = d1 * 0.004 - 0.0015
    h2 = d2 * 0.0015 - 0.0012
    h2 = np.where(nz.band(3, 12, 1.5) > 0.3, h2, -1.0)     # grit only in patches
    h = np.maximum(np.maximum(matrix_h, h1), h2)
    top1 = h1 >= np.maximum(matrix_h, h2)
    top2 = (~top1) & (h2 > matrix_h)
    mat = (0.27 * (1 + nz.band(1, 4, 2.0) * 0.07 + nz.band(60, 200, 0.5) * 0.04))[..., None] * np.array([1.01, 1.0, 0.975])
    alb = np.where(top1[..., None], c1, np.where(top2[..., None], c2, mat))
    rough = np.where(top1 | top2, 0.55 + nz.band(30, 100, 1) * 0.04, 0.90)
    return alb, h, rough, 1.2


def spalled(nz: Noise):
    ridged = 1 - np.abs(nz.band(4, 24, 1.8))
    f1, f2, _ = nz.worley(7)
    crack = smooth(0.0, 0.12, f2 - f1)
    frac = ridged * 0.6 + crack * 0.4 + nz.band(30, 120, 1.0) * 0.08
    frac = (frac - frac.min()) / (frac.max() - frac.min())
    steps = 4
    terr = np.floor(frac * steps) / steps + smooth(0, 1, (frac * steps) % 1.0) / steps * 0.35
    h_frac = (terr - 0.5) * 0.03 + nz.band(60, 250, 0.6) * 0.0006
    a_alb, a_h, a_r, _ = aggregate(Noise(nz.n, int(nz.rng.integers(1 << 30))))
    stone_up = (a_h > 0.0004) & (frac < 0.6)
    h = h_frac + np.where(stone_up, a_h * 1.2, 0)
    lin = 0.50 * (1 + nz.band(2, 8, 1.5) * 0.06 + nz.band(60, 250, 0.5) * 0.08) * (0.8 + 0.2 * frac)   # fresh fracture: lighter
    alb = np.where(stone_up[..., None], a_alb, lin[..., None] * np.array([1.0, 0.99, 0.97]))
    # one bar across the tile, part-exposed, with a rust bleed below it
    n = nz.n
    y = (np.arange(n) + 0.5) / n * TILE_M
    bar_y = 0.62 * TILE_M
    dist = np.abs(y - bar_y)[:, None] * np.ones((1, n))
    show = smooth(-0.6, 0.2, nz.band(1, 3, 2.0)) * (frac < 0.7)
    bar = smooth(0.011, 0.008, dist) * show
    rib = 0.0006 * np.sin((np.arange(n) / n * TILE_M) / 0.012 * 2 * np.pi)[None, :]
    h = np.where(bar > 0.5, np.maximum(h, 0.006 + rib * bar), h)
    rust = np.array([0.157, 0.038, 0.017])          # sRGB about (110, 55, 35)
    below = (y[:, None] - bar_y)
    bleed = smooth(0.15, 0.0, below) * (below > 0) * smooth(0.0, 0.8, nz.band(2, 60, 1.2, stretch=(1.0, 10.0)) + 0.4) * show
    alb = alb * (1 - 0.5 * bleed[..., None]) + rust * 0.5 * bleed[..., None]
    alb = np.where(bar[..., None] > 0.5, rust * (0.8 + 0.2 * nz.band(40, 200, 0.5)[..., None]), alb)
    rough = np.where(stone_up, 0.75, 0.95) + nz.band(30, 120, 1) * 0.02
    return alb, h, rough, 1.6


def silt(nz: Noise):
    drift = nz.band(1, 6, 2.2)
    h = (drift * 0.6 + nz.band(10, 60, 1.2) * 0.3) * 0.002
    film = smooth(-1.2, 1.8, nz.band(2, 10, 1.8) + nz.band(10, 40, 1.2) * 0.4) * 0.6
    silt_c = np.array([0.135, 0.12, 0.09])          # grey-brown, sRGB about (105, 98, 85)
    film_c = np.array([0.075, 0.075, 0.05])         # olive-brown biofilm
    alb = silt_c * (1 + drift[..., None] * 0.08) * (1 - film[..., None]) + film_c * film[..., None]
    alb = alb * (1 + nz.band(60, 250, 0.5)[..., None] * 0.04)
    # hard fouling: sparse small cones
    f1, _, idn = nz.worley(60)
    rr = np.random.default_rng(nz.rng.integers(1 << 30))
    keep = (rr.random(3600) < 0.06)[idn] & (smooth(0.2, 1.2, nz.band(1, 3, 2.0)) > 0.5)
    rad = (0.08 + 0.2 * rr.random(3600))[idn]
    cone = np.where(keep, smooth(rad, 0.0, f1), 0)
    h = h + cone * 0.005
    alb = alb * (1 - 0.8 * cone[..., None]) + np.array([0.30, 0.28, 0.24]) * 0.8 * cone[..., None]
    rough = 0.95 - 0.5 * film
    return alb, h, rough, 0.7


def panel(nz: Noise):
    """Concrete cast against large steel form panels (2.4 m wide, 1.2 m tall): a smooth, faintly glossy face with
    release-agent swirl, thin grout fins at the panel joints, a slight step between panels, round form-tie cones on a
    600 mm grid (recessed, plugged with a darker mortar), and a few bugholes. The tile holds 2 x 4 panels."""
    n = nz.n
    pw, ph = 2.4, 1.2
    xs = (np.arange(n) + 0.5) / n * TILE_M
    X, Y = np.meshgrid(xs, xs)
    col, row = np.floor(X / pw).astype(int), np.floor(Y / ph).astype(int)
    rr = np.random.default_rng(nz.rng.integers(1 << 30))
    ncol, nrow = int(round(TILE_M / pw)), int(round(TILE_M / ph))
    step = rr.normal(size=(nrow, ncol)) * 0.0012                  # each panel sits a little proud or shy
    tone = rr.normal(size=(nrow, ncol)) * 0.03                    # each panel's own shade (form oil, age)
    dx = np.minimum(X % pw, pw - X % pw)                          # metres to a vertical joint
    dy = np.minimum(Y % ph, ph - Y % ph)                          # metres to a horizontal joint
    dj = np.minimum(dx, dy)
    fin = smooth(0.0035, 0.0, dj) * 0.002 * (0.5 + 0.5 * smooth(-1, 1, nz.band(4, 30, 1.5)))
    joint_dark = smooth(0.012, 0.0, dj)
    # form ties: a 600 mm grid inset 300 mm from the joints; each a 30 mm cone, plugged
    tx = np.abs(((X - 0.3) % 0.6) - 0.3); ty = np.abs(((Y - 0.3) % 0.6) - 0.3)
    dt = np.hypot(tx, ty)
    cone = smooth(0.016, 0.011, dt)
    plug = smooth(0.011, 0.009, dt)
    swirl = nz.band(2, 12, 1.8) * 0.5 + nz.band(12, 40, 1.4) * 0.3
    h = step[row % nrow, col % ncol] + fin - cone * 0.004 + plug * 0.0025 + nz.band(2, 6, 2.2) * 0.00015 \
        + nz.band(100, 400, 0.6) * 0.00003
    pit_d, pit = bugholes(nz, 25, 0.5 + 0.5 * smooth(0.0, 1.0, nz.band(1, 3, 2.0)))
    h = h - pit_d * 0.7
    lin = 0.36 * (1 + tone[row % nrow, col % ncol] + swirl * 0.035 + nz.band(1, 3, 2.0) * 0.05
                  + nz.band(150, 500, 0.2) * 0.012)
    bleed = smooth(0.05, 0.0, dj) * smooth(-0.5, 1.0, nz.band(3, 20, 1.5))    # grout bleed along the joints
    lin = lin * (1 - 0.16 * joint_dark - 0.06 * bleed) * (1 - 0.22 * pit)
    alb = lin[..., None] * np.array([1.0, 1.0, 0.985])
    alb = alb * (1 - plug[..., None]) + np.array([0.20, 0.20, 0.19]) * plug[..., None]
    alb = alb * (1 - 0.25 * (cone - plug)[..., None])
    rough = 0.62 + swirl * 0.04 + 0.12 * joint_dark + 0.2 * pit + 0.18 * cone   # smoother than timber-formed
    return alb, h, rough, 0.9


def pitted(nz: Noise):
    """A weathered face: the cement skin eroded into dense pits and pinholes, fine sand standing proud, a few small
    stones just showing. Rougher than the cast face, and as light."""
    sand = nz.band(150, 512, 0.0)
    f1, f2, idn = nz.worley(260)                                   # ~8 mm cells: pits 1-5 mm
    rr = np.random.default_rng(nz.rng.integers(1 << 30))
    k = 260 * 260
    rad = (0.12 + 0.3 * rr.random(k) ** 2)[idn]
    keep = (rr.random(k) < 0.55)[idn] & (smooth(-0.8, 0.8, nz.band(2, 8, 1.6)) > rr.random(k)[idn] * 0.8)
    pit = np.where(keep, smooth(rad, rad * 0.5, f1), 0.0)
    erosion = smooth(-1.0, 1.5, nz.band(2, 10, 1.8))              # where the skin has gone
    d1, c1, _ = stones(nz, 70)
    show = (d1 > 0.75) & (nz.band(6, 30, 1.2) > 1.3)
    h = nz.band(2, 6, 2.2) * 0.0003 - pit * (0.0015 + 0.002 * erosion) + sand * 0.00012 + np.where(show, d1 * 0.0012, 0)
    # as light as the cast face: weathering reads as roughness and relief, not as a darker colour (dark pits at
    # distance averaged to a dark, fuzzy band beside every arris)
    lin = 0.35 * (1 + nz.band(1, 3, 2.0) * 0.05 + sand * 0.05 + nz.band(10, 40, 1.2) * 0.03) * (1 - 0.12 * pit)
    alb = lin[..., None] * np.array([1.0, 0.99, 0.96])
    alb = np.where(show[..., None], c1 * 0.9, alb)
    rough = 0.9 + 0.08 * pit + sand * 0.02
    return alb, h, rough, 1.1


KINDS = {"cast": cast, "board": board, "aggregate": aggregate, "spalled": spalled, "silt": silt, "panel": panel, "pitted": pitted}
TILES = {"panel": 4.8}            # metres per tile where not TILE_M
SIZES = {"panel": 2048}           # pixels where not --size
NOTES = {
    "cast": "Clean smooth cast concrete: formwork undulation, cement-cream mottling, clustered bugholes.",
    "board": "Board-marked concrete: 125 mm planks with a grain imprint, staggered butt joints and grout fins.",
    "aggregate": "Worn concrete, the matrix eroded back and the stones (granite, tan quartz, some basalt) exposed.",
    "spalled": "Broken concrete: a terraced fracture through the aggregate, with a part-exposed rusting bar.",
    "silt": "Overlay: silt drifts, a slick olive biofilm and a few hard-fouling cones.",
    "panel": "Cast against 2.4 x 1.2 m steel form panels: smooth face, joint fins, plugged form-tie cones on a 600 mm grid.",
    "pitted": "Weathered face: the cement skin eroded into pits and pinholes, sand proud, a few small stones showing.",
}


def write(kind: str, size: int, seed: int):
    global TILE_M
    TILE_M = TILES.get(kind, 2.0)
    size = SIZES.get(kind, size)
    nz = Noise(size, seed)
    alb, h, rough, strength = KINDS[kind](nz)
    d = OUT / f"concrete_{kind}"
    d.mkdir(parents=True, exist_ok=True)
    Image.fromarray((to_srgb(alb) * 255 + 0.5).astype(np.uint8)).save(d / f"concrete_{kind}_albedo.jpg", quality=93)
    Image.fromarray((normal_from_height(h, strength) * 255 + 0.5).astype(np.uint8)).save(d / f"concrete_{kind}_normal.png")
    Image.fromarray((np.clip(rough, 0, 1) * 255 + 0.5).astype(np.uint8)).save(d / f"concrete_{kind}_roughness.jpg", quality=93)
    hn = np.clip(h / HEIGHT_RANGE_M + 0.5, 0, 1)
    Image.fromarray((hn * 255 + 0.5).astype(np.uint8)).save(d / f"concrete_{kind}_height.jpg", quality=93)
    (d / "source.json").write_text(json.dumps({
        "source": "generated", "generator": "tools/kiln_spike/plant/concrete_gen.py", "kind": kind, "seed": seed,
        "size_px": size, "tile_m": TILE_M, "height_range_m": HEIGHT_RANGE_M, "normal": "OpenGL (green up)",
        "notes": NOTES[kind], "issue": 2373}, indent=2) + "\n")
    print(f"{d.relative_to(ROOT)}: albedo sRGB mean {to_srgb(alb).mean():.2f}, rough {rough.mean():.2f}, "
          f"height {h.min()*1000:.1f}..{h.max()*1000:.1f} mm")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--size", type=int, default=1024)
    ap.add_argument("--only", default=",".join(KINDS))
    a = ap.parse_args()
    for k in a.only.split(","):
        write(k, a.size, 2373 + list(KINDS).index(k))   # a stable seed per kind


if __name__ == "__main__":
    main()
