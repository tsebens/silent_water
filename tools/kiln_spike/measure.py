"""True outline overlap: kiln's orthographic renders against the art masks. python3 measure.py <render stem> [sheet.png]"""
import sys
import numpy as np
from PIL import Image
stem = sys.argv[1]
S, HH, TY, PXM, ROW = 1024, 1.15, 1.03, 333.0, 720
k = (S / (2 * HH)) / PXM                       # render px per art px
tot, sheet = [], np.zeros((760, 1200, 3), np.uint8)
for i, v in enumerate(("front", "side", "back")):
    art = np.array(Image.open(f"out/art_mask_{v}.png")) > 127
    im = np.asarray(Image.open(f"{stem}.shot-0{i + 1}.png").convert("RGB")).astype(int)
    m = Image.fromarray(((np.abs(im - im[2, 2]).sum(2) > 24) * 255).astype(np.uint8))
    best = (0, 0, None)
    for dx in range(-30, 31):
        # art crop pixel (c, r) -> render pixel
        a = (k, 0, S / 2 - k * (200 + dx), 0, k, S / 2 + TY * S / (2 * HH) - k * ROW)
        r = np.array(m.transform((400, 760), Image.AFFINE, a, Image.BILINEAR)) > 127
        iou = (r & art).sum() / (r | art).sum()
        if iou > best[0]:
            best = (iou, dx, r)
    iou, dx, r = best
    tot.append(iou)
    print(f"{v}: IoU {iou:.4f} (shift {dx} px), model area {r.sum()} vs art {art.sum()}")
    c = np.zeros((760, 400, 3), np.uint8) + 40
    c[art & r] = (120, 200, 160); c[art & ~r] = (230, 80, 80); c[~art & r] = (80, 120, 240)
    sheet[:, i * 400:(i + 1) * 400] = c
print(f"mean {np.mean(tot):.4f}")
if len(sys.argv) > 2:
    Image.fromarray(sheet).save(sys.argv[2])
