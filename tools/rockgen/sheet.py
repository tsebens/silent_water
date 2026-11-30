"""Review sheets: every variant of a class on one image, software-rendered (no GPU), three-quarter view, one scale per sheet.

    uv run sheet.py [--out ../../assets/decorations/rocks/review] [--classes gravel cobbles ...]

Smooth-shaded with a fixed key light and the rock palette's base tone; faces are painter-sorted. The view is for judging
silhouette and variety, not final colour (the world's rock shader does that).
"""
from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

import rockgen
from library import DEFAULT_OUT, LIBRARY_SEED, LIBRARY_VARIANTS
from profiles import PROFILES

TILE = 360
COLS = 5
BG = (28, 34, 40)
ROLE_RGB = {"floor_rock": (122, 116, 106), "floor_rock_light": (166, 160, 148), "floor_rock_black": (70, 68, 66)}
LIGHT = np.array([0.4, 0.8, 0.45]) / np.linalg.norm([0.4, 0.8, 0.45])


def view_matrix(yaw: float = 35.0, pitch: float = 28.0) -> np.ndarray:
    y, p = np.radians(yaw), np.radians(pitch)
    ry = np.array([[np.cos(y), 0, np.sin(y)], [0, 1, 0], [-np.sin(y), 0, np.cos(y)]])
    rx = np.array([[1, 0, 0], [0, np.cos(p), -np.sin(p)], [0, np.sin(p), np.cos(p)]])
    return rx @ ry


def draw_rock(img: Image.Image, rock: rockgen.Rock, origin: tuple[int, int], scale: float, ground: bool = True) -> None:
    m = rock.visual
    rot = view_matrix()
    v = m.verts @ rot.T
    n = rockgen.vertex_normals(m) @ rot.T
    ld = LIGHT @ rot.T
    cx, cy = origin
    sx = cx + v[:, 0] * scale
    sy = cy - v[:, 1] * scale
    depth = v[:, 2]
    d = ImageDraw.Draw(img)
    if ground:                                   # a disc at the ground plane so burial reads
        r = float(np.max(np.hypot(m.verts[:, 0], m.verts[:, 2]))) * 1.15
        a = np.linspace(0, 2 * np.pi, 48)
        g = np.stack([r * np.cos(a), np.zeros_like(a), r * np.sin(a)], 1) @ rot.T
        d.polygon([(cx + x * scale, cy - y * scale) for x, y, _ in g], fill=(44, 52, 58))
    order = np.argsort(-depth[m.tris].mean(axis=1))      # far first (view looks down -z, so larger z is nearer: draw smaller z first)
    order = order[::-1]
    for t in order:
        a, b, c = m.tris[t]
        if np.cross(v[b] - v[a], v[c] - v[a])[2] <= 0:   # back face
            continue
        nn = (n[a] + n[b] + n[c])
        nn = nn / (np.linalg.norm(nn) + 1e-12)
        k = 0.35 + 0.65 * max(0.0, float(nn @ ld))
        base = ROLE_RGB.get(m.roles[t], (120, 116, 108))
        col = tuple(int(min(255, ch * k * 1.15)) for ch in base)
        d.polygon([(sx[a], sy[a]), (sx[b], sy[b]), (sx[c], sy[c])], fill=col, outline=col)


def class_sheet(cls: str, out: Path) -> Path:
    rocks = [rockgen.make_rock(cls, v, LIBRARY_SEED) for v in range(LIBRARY_VARIANTS)]
    extent = max(float(np.abs(r.visual.verts).max()) for r in rocks)
    scale = TILE * 0.36 / extent
    rows = -(-len(rocks) // COLS)
    img = Image.new("RGB", (COLS * TILE, rows * TILE), BG)
    d = ImageDraw.Draw(img)
    for i, r in enumerate(rocks):
        tx, ty = (i % COLS) * TILE, (i // COLS) * TILE
        draw_rock(img, r, (tx + TILE // 2, ty + int(TILE * 0.58)), scale)
        size = float(max(np.ptp(r.visual.verts[:, 0]), np.ptp(r.visual.verts[:, 2]), np.ptp(r.visual.verts[:, 1])))
        d.text((tx + 8, ty + 6), f"{r.name}  {size:.2f} m  {len(r.visual.tris)} tris", fill=(220, 220, 220))
    path = out / f"{cls}_sheet.png"
    out.mkdir(parents=True, exist_ok=True)
    img.save(path, optimize=True)
    return path


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT / "review")
    ap.add_argument("--classes", nargs="*", default=list(PROFILES), choices=sorted(PROFILES))
    a = ap.parse_args()
    for cls in a.classes:
        print(class_sheet(cls, a.out))


if __name__ == "__main__":
    main()
