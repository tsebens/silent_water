"""Section sheets of the fast shaped models against their Tripo parts. python shaped_view.py <fit.json> <out.png>"""
import json, sys
import numpy as np
from PIL import Image
import shaped as S
P = dict(S.START); P.update(json.load(open(sys.argv[1]))["params"])
rows = []
for part in S.SPEC:
    T, sl = S.target(part)
    O = S.occupancy(S.items(P, part), sl)
    tiles = []
    for ax in (2, 0, 1):
        n = T.shape[ax]
        for frac in (0.3, 0.5, 0.7):
            i = int(n * frac)
            a, b = np.take(O, i, ax), np.take(T, i, ax)
            im = np.zeros(a.shape + (3,), np.uint8) + 40
            im[a & b] = (120, 200, 160); im[b & ~a] = (230, 80, 80); im[a & ~b] = (80, 120, 240)
            im = im.transpose(1, 0, 2)[::-1] if ax != 1 else im
            t = Image.fromarray(np.ascontiguousarray(im)); k = 190 / max(t.size)
            tiles.append(t.resize((int(t.width * k), int(t.height * k)), Image.NEAREST))
    row = Image.new("RGB", (200 * 9, 200), (20, 20, 20))
    for j, t in enumerate(tiles):
        row.paste(t, (j * 200 + 5, 5))
    rows.append(row)
sheet = Image.new("RGB", (1800, 200 * len(rows)))
for j, r in enumerate(rows):
    sheet.paste(r, (0, j * 200))
sheet.save(sys.argv[2])
