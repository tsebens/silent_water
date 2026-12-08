"""Re-bind the rigid parts of the rigged suit: python rebind.py <in.glb> <out.glb>

Tripo's skin weights are smooth, so plates bend with the limbs. Here each rigid part follows exactly one bone, and the
torso stops following the arms and the head (#2282). Limbs and hands keep Tripo's weights. Only the JOINTS_0 and
WEIGHTS_0 data change; the file is otherwise byte for byte the same. The part numbers and bones are the hard suit's."""
import json, struct, sys
import numpy as np

# part -> the one bone it follows
# (shoulder plates ride the upper arm: on the collar bone they stay behind and the arm pulls out from under them)
RIGID = {5: "Head", 6: "Spine02", 7: "Spine02", 10: "L_Upperarm", 11: "R_Upperarm",
         12: "Spine02", 13: "Spine02", 14: "Spine02", 15: "Spine02"}
# part -> (bones whose pull is handed to another bone, that bone): the torso's chest must not follow arms or head
REDIRECT = {0: (("Clavicle", "Upperarm", "Forearm", "Hand", "Neck", "Head"), "Spine02")}

src, dst = sys.argv[1], sys.argv[2]
raw = open(src, "rb").read()
n = struct.unpack_from("<I", raw, 12)[0]; doc = json.loads(raw[20:20 + n]); bin0 = 20 + n + 8
buf = bytearray(raw)
nodes = doc["nodes"]; names = [nodes[i]["name"] for i in doc["skins"][0]["joints"]]
DT = {5126: "<f4", 5123: "<u2", 5121: "u1"}

def view(i):
    a = doc["accessors"][i]; bv = doc["bufferViews"][a["bufferView"]]
    assert a["type"] == "VEC4" and not bv.get("byteStride")
    dt = np.dtype(DT[a["componentType"]]); off = bin0 + bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    return np.frombuffer(buf, dt, a["count"] * 4, off).reshape(a["count"], 4), a["componentType"]

def put(arr, w, kind):
    """Write float weights back in the accessor's own type."""
    arr[:] = w if kind == 5126 else np.round(w * np.iinfo(arr.dtype).max)

for nd in nodes:
    if "mesh" not in nd or "tripo_part" not in nd.get("name", ""): continue
    part = int(nd["name"].split("_")[-1])
    for p in doc["meshes"][nd["mesh"]]["primitives"]:
        J, _ = view(p["attributes"]["JOINTS_0"]); Wraw, kind = view(p["attributes"]["WEIGHTS_0"])
        W = Wraw.astype("f8") if kind == 5126 else Wraw.astype("f8") / np.iinfo(Wraw.dtype).max
        if part in RIGID:
            J[:] = 0; J[:, 0] = names.index(RIGID[part]); W[:] = 0; W[:, 0] = 1
        elif part in REDIRECT:
            keys, to = REDIRECT[part]; target = names.index(to)
            moved = np.isin(J, [i for i, b in enumerate(names) if any(k in b for k in keys)]) & (W > 0)
            for v in np.nonzero(moved.any(1))[0]:
                add = W[v][moved[v]].sum(); W[v][moved[v]] = 0
                slot = np.nonzero((J[v] == target) & (W[v] > 0))[0]
                slot = slot[0] if len(slot) else np.nonzero(W[v] == 0)[0][0]
                J[v, slot] = target; W[v, slot] += add
            J[W == 0] = 0
        else:
            continue
        put(Wraw, W / W.sum(1, keepdims=True), kind)
        print(nd["name"], "rigid to " + RIGID[part] if part in RIGID else "arms and head handed to " + REDIRECT[part][1])
open(dst, "wb").write(buf)
