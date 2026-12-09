"""Orthographic flat-shaded views of the scout6m STLs (painter's algorithm, numpy + PIL), plus the side silhouette
over the concept art. Run: python3 render_views.py <out_dir> <side_profile.png>"""
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

from trace import S as M_PER_PX, XC, YC

PX_PER_M = 60
GRID = (70, 86, 100)
BG = (40, 52, 64)
COLOURS = {"hull": np.array([170, 172, 176]), "dome": np.array([150, 200, 230]), "duct": np.array([70, 72, 76])}


def read_stl(path: Path) -> np.ndarray:
    data = path.read_bytes()
    if data[:5] == b"solid" and b"facet" in data[:400]:
        v = [list(map(float, l.split()[1:4])) for l in data.decode().splitlines() if l.strip().startswith("vertex")]
        return np.array(v).reshape(-1, 3, 3)
    n = struct.unpack("<I", data[80:84])[0]
    arr = np.frombuffer(data[84:84 + n * 50], dtype=np.dtype([("n", "<3f4"), ("v", "<9f4"), ("a", "<u2")]))
    return arr["v"].reshape(-1, 3, 3).astype(float)


# view: (right axis, up axis, toward-viewer axis), each (index, sign)
VIEWS = {
    "side": ((2, 1), (1, 1), (0, 1)),    # from starboard (+X), bow (-Z) to the left
    "top": ((2, 1), (0, -1), (1, 1)),    # from above, bow to the left, starboard down
    "front": ((0, -1), (1, 1), (2, -1)), # looking aft at the bow
    "back": ((0, 1), (1, 1), (2, 1)),    # looking forward at the stern
}


def render(parts: dict[str, np.ndarray], view: str, size: tuple[int, int]) -> Image.Image:
    (ri, rs), (ui, us), (di, ds) = VIEWS[view]
    w, h = size
    img = Image.new("RGB", size, BG)
    d = ImageDraw.Draw(img)
    cx, cy = w / 2, h / 2
    for m in range(-12, 13):  # 1 m grid
        x = cx + m * PX_PER_M
        y = cy - m * PX_PER_M
        d.line([(x, 0), (x, h)], fill=GRID)
        d.line([(0, y), (w, y)], fill=GRID)
    light = np.array([0.4, 0.7, 0.6])
    light /= np.linalg.norm(light)
    tris = []
    for name, t in parts.items():
        n = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0])
        n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
        view_dir = np.zeros(3)
        view_dir[di] = ds
        facing = n @ view_dir
        shade = 0.35 + 0.65 * np.clip(np.abs(n @ light), 0, 1)
        depth = (t[:, :, di] * ds).mean(axis=1)
        for k in range(len(t)):
            tris.append((depth[k], name, t[k], shade[k] if facing[k] > -0.2 else shade[k] * 0.7))
    tris.sort(key=lambda r: r[0])
    for _, name, t, s in tris:
        pts = [(cx + p[ri] * rs * PX_PER_M, cy - p[ui] * us * PX_PER_M) for p in t]
        c = tuple(int(v) for v in np.clip(COLOURS[name] * s, 0, 255))
        d.polygon(pts, fill=c)
    # 1.8 m crew figure for scale, standing on the lowest point
    lo = min(p[:, :, ui].min() * (1 if us > 0 else -1) for p in parts.values())
    fx = w - 70
    d.rectangle([fx - 8, cy - (lo + 1.8) * PX_PER_M, fx + 8, cy - lo * PX_PER_M], fill=(20, 24, 30))
    d.ellipse([fx - 10, cy - (lo + 1.8) * PX_PER_M - 18, fx + 10, cy - (lo + 1.8) * PX_PER_M + 2], fill=(20, 24, 30))
    d.text((8, 8), f"{view}  (grid 1 m, figure 1.8 m)", fill=(230, 230, 230))
    return img


def overlay(parts: dict[str, np.ndarray], art: Path) -> Image.Image:
    """The model's side silhouette drawn on the art at the trace's scale."""
    im = Image.open(art).convert("RGBA")
    mask = Image.new("L", im.size, 0)
    d = ImageDraw.Draw(mask)
    for t in parts.values():
        for tri in t:
            d.polygon([(XC + p[2] / M_PER_PX, YC - p[1] / M_PER_PX) for p in tri], fill=255)
    edge = mask.filter(__import__("PIL.ImageFilter", fromlist=["FIND_EDGES"]).FIND_EDGES)
    tint = Image.new("RGBA", im.size, (0, 255, 200, 0))
    tint.putalpha(mask.point(lambda v: 70 if v else 0))
    out = Image.alpha_composite(im, tint)
    red = Image.new("RGBA", im.size, (255, 40, 40, 255))
    red.putalpha(edge.point(lambda v: 255 if v else 0))
    return Image.alpha_composite(out, red).convert("RGB")


def main() -> None:
    out = Path(sys.argv[1])
    parts = {n: read_stl(out / f"scout6m_{n}.stl") for n in ("hull", "dome", "duct")}
    for view, size in (("side", (1000, 500)), ("top", (1000, 400)), ("front", (480, 500)), ("back", (480, 500))):
        render(parts, view, size).save(out / f"view_{view}.png")
    overlay(parts, Path(sys.argv[2])).save(out / "side_over_art.png")


if __name__ == "__main__":
    main()
