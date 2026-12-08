"""Outline masks of the three turnaround views. The background is a smooth grey gradient and the figures have dark
outlines, so: mark pixels that are locally smooth and close to the background's column colour, keep those connected
to the frame's border, and the figure is everything else. Writes out/art_mask_{front,side,back}.png (400x760 crops:
x = centre +-200, y = ground-720 .. ground+40) and a check sheet."""
import sys
import numpy as np
from PIL import Image
from scipy import ndimage as ndi

ART = sys.argv[1]
GROUND, CENTRES = 722, {"front": 268, "side": 720, "back": 1131}
im = np.asarray(Image.open(ART).convert("RGB")).astype(float)
grey = im.mean(axis=2)
bg_row = np.median(im[:, :12].reshape(im.shape[0], -1, 3), axis=1)            # background colour per row (left margin)
dist = np.abs(im - bg_row[:, None, :]).sum(axis=2)
gx, gy = np.gradient(ndi.gaussian_filter(grey, 0.8))
smooth = (np.hypot(gx, gy) < 2.2) & (dist < 38)
smooth[GROUND - 3:GROUND + 6] = False                                           # the ground line is not background
lab, n = ndi.label(smooth)
border = set(np.unique(np.concatenate([lab[0], lab[:GROUND - 4, 0], lab[:GROUND - 4, -1]]))) - {0}
# Background pockets closed off only by the ground line (the gap between the legs) are background too.
sizes = ndi.sum(smooth, lab, range(n + 1))
border |= {int(l) for l in np.unique(lab[GROUND - 6]) if l and sizes[l] > 400}
bgmask = np.isin(lab, list(border))
fig = ~bgmask
fig[GROUND - 4:] = False
fig = ndi.binary_opening(ndi.binary_fill_holes(ndi.binary_closing(fig, iterations=2)), iterations=2)
sheet = []
for name, cx in CENTRES.items():
    y0 = GROUND - 720
    m = np.zeros((760, 400), bool)
    src = fig[max(0, y0):GROUND + 40, cx - 200:cx + 200]
    m[-src.shape[0]:, :src.shape[1]] = src
    lab2, n2 = ndi.label(m)                                                     # keep the one big figure
    if n2 > 1:
        m = lab2 == (1 + np.argmax(ndi.sum(m, lab2, range(1, n2 + 1))))
    m = ndi.binary_fill_holes(m)
    Image.fromarray((m * 255).astype(np.uint8)).save(f"out/art_mask_{name}.png")
    crop = np.zeros((760, 400, 3), np.uint8) + 128
    a = im[max(0, y0):GROUND + 40, cx - 200:cx + 200].astype(np.uint8)
    crop[-a.shape[0]:, :a.shape[1]] = a
    edge = m ^ ndi.binary_erosion(m, iterations=2)
    crop[edge] = (255, 0, 255)
    sheet.append(crop)
    print(name, int(m.sum()))
Image.fromarray(np.concatenate(sheet, axis=1)).save("out/art_mask_check.png")
