"""Review sheet of the vent shape library: every shape on one image, software-rendered, three-quarter view.

    uv run chimney_sheet.py [--out ../../assets/decorations/vents/review/shapes.png]

One row group per kind, each kind at its own scale (written under every tile with the shape's size and triangle count),
smooth-shaded with the rock sheet's key light. For judging silhouette and variety, not colour.
"""
from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

import chimney
import rockgen
import sheet

TILE = 340
COLS = 4
BG = sheet.BG
ROLE_RGB = {chimney.ROLE_SPIRE: (74, 70, 68), chimney.ROLE_BASE: (126, 118, 108)}


def sheet_image() -> Image.Image:
    groups = [(kind, [chimney.make_vent(kind, v, chimney.LIBRARY_SEED) for v in range(k.variants)]) for kind, k in chimney.KINDS.items()]
    rows = sum(-(-len(vs) // COLS) for _, vs in groups)
    img = Image.new("RGB", (COLS * TILE, rows * TILE), BG)
    d = ImageDraw.Draw(img)
    sheet.ROLE_RGB.update(ROLE_RGB)
    row = 0
    for kind, vents in groups:
        reach = max(max(float(np.ptp(v.visual.verts[:, 0])), float(np.ptp(v.visual.verts[:, 2])), float(v.visual.verts[:, 1].max()) * 1.2) for v in vents)
        scale = TILE * 0.7 / reach
        for i, v in enumerate(vents):
            tx, ty = (i % COLS) * TILE, (row + i // COLS) * TILE
            rock = rockgen.Rock(v.name, v.visual, None, 0.0, 0.0)
            sheet.draw_rock(img, rock, (tx + TILE // 2, ty + int(TILE * 0.8)), scale)
            ext = v.visual.verts.max(axis=0) - v.visual.verts.min(axis=0)
            size = f"{v.visual.verts[:, 1].max():.1f} m tall" if kind != "mound" else f"{max(ext[0], ext[2]):.1f} m across"
            d.text((tx + 8, ty + 6), f"{v.name}  {size}  {len(v.visual.tris)} tris  {len(v.pieces)} col", fill=(220, 220, 220))
        row += -(-len(vents) // COLS)
    return img


def write(out: Path) -> Path:
    out.parent.mkdir(parents=True, exist_ok=True)
    sheet_image().save(out, optimize=True)
    return out


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=Path, default=chimney.DEFAULT_OUT / chimney.REVIEW_SHEET)
    print(write(ap.parse_args().out))


if __name__ == "__main__":
    main()
