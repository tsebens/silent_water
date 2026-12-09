"""Lay a transparent Blender render over the art: tint plus a red outline. python3 overlay_hd.py <art> <render> <out>"""
import sys

from PIL import Image, ImageFilter

art = Image.open(sys.argv[1]).convert("RGBA")
ren = Image.open(sys.argv[2]).convert("RGBA").resize(art.size)
alpha = ren.split()[3].point(lambda v: 255 if v > 128 else 0)
edge = alpha.filter(ImageFilter.FIND_EDGES).filter(ImageFilter.MaxFilter(3))
tint = Image.new("RGBA", art.size, (0, 255, 200, 0))
tint.putalpha(alpha.point(lambda v: 55 if v else 0))
out = Image.alpha_composite(art, tint)
red = Image.new("RGBA", art.size, (255, 50, 50, 255))
red.putalpha(edge)
out = Image.alpha_composite(out, red).convert("RGB")
out.save(sys.argv[3])
side = Image.new("RGB", (art.width * 2 + 10, art.height), (15, 15, 15))
side.paste(art.convert("RGB"), (0, 0))
bg = Image.new("RGBA", art.size, (28, 38, 48, 255))
side.paste(Image.alpha_composite(bg, ren).convert("RGB"), (art.width + 10, 0))
side.save(sys.argv[3].replace(".png", "_pair.png"))
