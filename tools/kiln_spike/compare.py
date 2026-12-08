"""Turnaround art beside matching renders, at the same scale. python3 compare.py <art.png> <render stem> <out.png>
Render shots are orthographic, halfHeight 1.15 m centred at y=1.03, so 1 m = size/2.3 px."""
import sys
from PIL import Image
art = Image.open(sys.argv[1]).convert("RGB")
PXM, GROUND = 333.0, 722           # art scale and ground line
CENTRES = {"front": 268, "side": 720, "back": 1131}
H = 760
out = Image.new("RGB", (6 * 400 + 70, H), (128, 128, 128))
for i, (name, cx) in enumerate(CENTRES.items()):
    a = art.crop((cx - 200, GROUND - 720, cx + 200, GROUND + 40))
    out.paste(a, (i * 810, 0))
    r = Image.open(f"{sys.argv[2]}.shot-0{i + 1}.png").convert("RGB")
    k = PXM / (r.height / 2.3)
    r = r.resize((int(r.width * k), int(r.height * k)), Image.LANCZOS)
    gy = int((1.03 + 1.15) * PXM)                     # ground line row in the scaled render (from its top: y=2.18 m)
    cxr = r.width // 2
    out.paste(r.crop((cxr - 200, gy - 720, cxr + 200, gy + 40)), (i * 810 + 400, 0))
out.save(sys.argv[3])
