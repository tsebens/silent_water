import sys
from PIL import Image, ImageDraw, ImageFont
view = sys.argv[1]; names = ["bedded", "massive", "eroded", "fluted"]
ims = [Image.open(f"out/w_{n}/r_{view}.png").convert("RGB") for n in names]
w, h = ims[0].size; s = Image.new("RGB", (w * 2, h * 2))
try: f = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 54)
except Exception: f = ImageFont.load_default()
for i, (n, im) in enumerate(zip(names, ims)):
    s.paste(im, ((i % 2) * w, (i // 2) * h)); ImageDraw.Draw(s).text(((i % 2) * w + 30, (i // 2) * h + 24), n, fill=(240, 240, 240), font=f)
s.save(f"out/styles_{view}.png")
