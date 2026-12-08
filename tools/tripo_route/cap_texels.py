"""Reserve a patch of the atlas for cap faces: python cap_texels.py <low.glb> <mask_a> <mask_b> <normal> <ao> <edges>

Caps (export_game_bpy.py) close the open edges of overlapping parts. They are new faces with no baked texels, so this
finds an empty square of the atlas and paints it as plain dark rubber in every map: the soft class, a flat normal, half
occlusion, no edge. Prints CAP_UV <u> <v> <half>, the patch centre and usable half-size in glTF UVs, for the export."""
import json, struct, sys
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as ndi

glb, paths = sys.argv[1], sys.argv[2:7]
PATCH, MARGIN = 12, 7  # texels of a 2048 map: the square the cap UVs use, and clear space around it
f = open(glb, "rb"); f.read(12); n, _ = struct.unpack("<I4s", f.read(8)); doc = json.loads(f.read(n)); bl, _ = struct.unpack("<I4s", f.read(8)); buf = f.read(bl)
def acc(i):
    a = doc["accessors"][i]; bv = doc["bufferViews"][a["bufferView"]]; k = {"VEC2": 2, "SCALAR": 1}[a["type"]]
    dt = np.dtype({5126: "<f4", 5125: "<u4", 5123: "<u2", 5121: "u1"}[a["componentType"]])
    return np.frombuffer(buf, dt, a["count"] * k, bv.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(a["count"], k)
W = 2048; cover = Image.new("L", (W, W), 0); d = ImageDraw.Draw(cover)
for nd in doc["nodes"]:
    if "mesh" not in nd or "tripo_part" not in nd.get("name", ""): continue
    for p in doc["meshes"][nd["mesh"]]["primitives"]:
        uv = acc(p["attributes"]["TEXCOORD_0"]) * W; idx = acc(p["indices"]).reshape(-1, 3)
        for t in idx: d.polygon([tuple(uv[t[0]]), tuple(uv[t[1]]), tuple(uv[t[2]])], fill=255, outline=255)
free = ndi.distance_transform_edt(np.asarray(cover) == 0)  # distance to the nearest used texel
free[:64] = 0; free[-64:] = 0; free[:, :64] = 0; free[:, -64:] = 0
y, x = np.unravel_index(free.argmax(), free.shape); need = PATCH / 2 + MARGIN
assert free[y, x] >= need * 1.42, f"no empty square of {2 * need:.0f} texels in the atlas (largest clear radius {free[y, x]:.0f})"
fill = [(255, 0, 0), (0, 0, 0), (128, 128, 255), (128, 128, 128), (0, 0, 0)]  # mask_a, mask_b, normal, ao, edges
for path, colour in zip(paths, fill):
    im = Image.open(path); s = im.width / W; r = need * s
    ImageDraw.Draw(im).rectangle([x * s - r, y * s - r, x * s + r, y * s + r], fill=colour if im.mode != "L" else colour[0])
    im.save(path)
print("CAP_UV", round(x / W, 5), round(y / W, 5), round(PATCH / 2 / W, 5))
