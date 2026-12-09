"""True per-part scores of a baked kiln suit. python vox_score.py <kiln_parts.npz> [sections.png]"""
import sys, json
import numpy as np
from PIL import Image
import suit_vox as SV, meshio as M
lab, near = SV.territories(); K = SV.kiln_union(sys.argv[1])
res = SV.part_scores(K, lab, near)
for g, r in res.items():
    print(f"{g:9s} overlap {r['overlap']:.3f}  fill {r['fill']:.3f}  spill {r['spill']:.3f}  kiln {r['kiln_L']:.1f} L  tripo {r['tripo_L']:.1f} L")
T = lab > 0
print(f"whole suit overlap {SV.iou(K, T):.3f}; mean of parts {np.mean([r['overlap'] for r in res.values()]):.3f}")
json.dump(res, open(sys.argv[1].replace(".npz", "_score.json"), "w"), indent=1)
if len(sys.argv) > 2:
    def tile(sa, sb, kind):
        im = np.zeros(sa.shape + (3,), np.uint8) + 40
        im[sa & sb] = (120, 200, 160); im[sb & ~sa] = (230, 80, 80); im[sa & ~sb] = (80, 120, 240)
        im = im.transpose(1, 0, 2)[::-1, ::-1] if kind == "side" else im[::-1]
        return Image.fromarray(np.ascontiguousarray(im)).resize((im.shape[1] * 3, im.shape[0] * 3), Image.NEAREST)
    zi = lambda z: int((z - M.ORIGIN[2]) / M.H); xi = lambda x: int((x - M.ORIGIN[0]) / M.H)
    tiles = [tile(K[:, :, zi(0.0)], T[:, :, zi(0.0)], "side"), tile(K[:, :, zi(0.18)], T[:, :, zi(0.18)], "side"),
             tile(K[xi(0.0)], T[xi(0.0)], "front"), tile(K[xi(-0.3)], T[xi(-0.3)], "front")]
    sheet = Image.new("RGB", (sum(t.width for t in tiles), max(t.height for t in tiles)), (40, 40, 40)); x = 0
    for t in tiles:
        sheet.paste(t, (x, 0)); x += t.width
    sheet.save(sys.argv[2])
