"""Lay a sweep's renders out on one labelled sheet (#2377). Called by sweep.mjs.

    python3 tools/structure_kit/sheet.py <sweep.json> <renders dir> <sheet.jpg>
"""

import json
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw


def main() -> None:
    sweep, renders, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    rows = [r for r in json.loads(sweep.read_text()) if r["built"]]
    if not rows:
        raise SystemExit("sheet: no variant built")
    tiles = [Image.open(renders / f"{r['name']}.jpg").convert("RGB") for r in rows]
    w, h = tiles[0].size
    cols = min(3, len(tiles))
    band = 34
    sheet = Image.new("RGB", (cols * w, math.ceil(len(tiles) / cols) * (h + band)), (10, 14, 16))
    draw = ImageDraw.Draw(sheet)
    for i, (row, tile) in enumerate(zip(rows, tiles)):
        x, y = (i % cols) * w, (i // cols) * (h + band)
        sheet.paste(tile, (x, y + band))
        params = ", ".join(f"{k} {v}" for k, v in row["params"].items()) or "defaults"
        draw.text((x + 8, y + 4), row["name"], fill=(242, 178, 70))
        draw.text((x + 8, y + 18), f"{params}  |  {row['tris']} tris, {row['sockets']} sockets", fill=(210, 214, 214))
    sheet.save(out, quality=90)
    print(f"{out}: {len(tiles)} variants")


main()
