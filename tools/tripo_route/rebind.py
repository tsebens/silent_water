"""Re-bind the rigid parts of the rigged suit: python rebind.py <in.glb> <out.glb> <mask_a.png>

Tripo's skin weights are smooth, so plates bend with the limbs. Here each rigid part follows exactly one bone, and the
torso stops following the arms and the head (#2282). Limbs and hands keep Tripo's weights. The helmet has a joint
band: where its open edge meets the torso, the edge follows the torso's bone and fades back to the helmet's own over
a few centimetres, so the neck seam stays closed when the head turns (#2283).
Flex is kept to one class, the rubber (soft, mask_a red). On the limbs every stretch of painted surface between two
gaskets is rigid on the bone that already moved it most, and only the rubber between them blends, from one plate's
bone to the next. The helmet's joint band also moves rubber vertices only. Only the JOINTS_0 and
WEIGHTS_0 data change; the file is otherwise byte for byte the same. The part numbers and bones are the hard suit's."""
import json, struct, sys
import numpy as np
from PIL import Image

# part -> the one bone it follows
# (shoulder plates ride the upper arm: on the collar bone they stay behind and the arm pulls out from under them)
RIGID = {5: "Head", 6: "Spine02", 7: "Spine02", 10: "L_Upperarm", 11: "R_Upperarm",
         12: "Spine02", 13: "Spine02", 14: "Spine02", 15: "Spine02"}
# part -> (bones whose pull is handed to another bone, that bone): the torso's chest must not follow arms or head
REDIRECT = {0: (("Clavicle", "Upperarm", "Forearm", "Hand", "Neck", "Head"), "Spine02")}

# part -> (bone its seam with the torso follows, band width in metres). Only the helmet: an arm's open edge is its
# crew band, which a joint band stretches across the armpit; the arms get a gaiter in export_game_bpy.py instead.
BANDS = {5: ("Spine02", 0.04)}
# parts whose painted surface is split into rigid plates by its rubber gaskets: legs and arms
SEGMENTED = (1, 2, 3, 4)
TORSO, SEAM_REACH = 0, 0.03  # an open-edge vertex this close to the torso is on the seam

src, dst = sys.argv[1], sys.argv[2]
mask = np.asarray(Image.open(sys.argv[3]).convert("RGB"))[..., 0]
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

def vec3(i):
    a = doc["accessors"][i]; bv = doc["bufferViews"][a["bufferView"]]
    return np.frombuffer(buf, "<f4", a["count"] * 3, bin0 + bv.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, 3)

def indices(i):
    a = doc["accessors"][i]; bv = doc["bufferViews"][a["bufferView"]]; dt = {5125: "<u4", 5123: "<u2", 5121: "u1"}[a["componentType"]]
    return np.frombuffer(buf, dt, a["count"], bin0 + bv.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, 3).astype(np.int64)

def main_bone(i):
    """Twist and share bones only follow the bone they hang on: count them as that bone."""
    while "Twist" in names[i] or "ShareBone" in names[i]: i = joints.index(parent_node[joints[i]])
    return i

joints = doc["skins"][0]["joints"]; parent_node = {c: i for i, nd in enumerate(nodes) for c in nd.get("children", [])}
MAIN = [main_bone(i) for i in range(len(names))]

def vec2(i):
    a = doc["accessors"][i]; bv = doc["bufferViews"][a["bufferView"]]
    return np.frombuffer(buf, "<f4", a["count"] * 2, bin0 + bv.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, 2)

def is_soft(uv):
    """Whether each vertex sits on the rubber class: mask_a's red at its UV."""
    px = np.clip((uv * mask.shape[0]).astype(int), 0, mask.shape[0] - 1)
    return mask[px[:, 1], px[:, 0]] > 127

def plates(P, T, J, W, soft):
    """Rigid plates and blending gaskets. Returns dense weights (vertex x bone)."""
    _, weld = np.unique(np.round(P, 5), axis=0, return_inverse=True); n = weld.max() + 1
    dense = np.zeros((n, len(names))); cnt = np.zeros(n); wsoft = np.zeros(n)
    for v in range(len(P)): dense[weld[v], J[v]] += W[v]
    np.add.at(cnt, weld, 1); np.add.at(wsoft, weld, soft); dense /= dense.sum(1, keepdims=True); wsoft = wsoft / cnt > 0.5
    anchor = wsoft & (dense.max(1) > 0.999)  # a gaiter's anchored ring: already on one bone, leave it there
    t = weld[T]; e = np.unique(np.sort(np.concatenate([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]]), axis=1), axis=0)
    # a painted vertex goes wholly to the bone that moved it most (twist and share bones count as the bone they hang on),
    # so a plate is the painted surface one bone owns; where no gasket parts two plates, they meet in a hard seam
    main = np.zeros((n, len(names)))
    for b in range(len(names)): main[:, MAIN[b]] += dense[:, b]
    hard = ~wsoft; owner = main[hard].argmax(1); dense[hard] = 0; dense[np.nonzero(hard)[0], owner] = 1; count = len(np.unique(owner))
    free = wsoft & ~anchor; nb = [[] for _ in range(n)]
    for a, b in e: nb[a].append(b); nb[b].append(a)
    idx = [i for i in np.nonzero(free)[0] if nb[i]]
    for _ in range(60):  # the rubber takes the average of its neighbours; plates and anchors stay fixed
        new = np.array([dense[nb[i]].mean(0) for i in idx]) if idx else np.zeros((0, len(names)))
        dense[idx] = new
    return dense[weld], count, int(free.sum())

def open_edge_points(P, T):
    """Positions on the part's open edges. Vertices are welded by position first: the file splits them at UV seams."""
    _, weld = np.unique(np.round(P, 5), axis=0, return_inverse=True); t = weld[T]
    e = np.sort(np.concatenate([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]]), axis=1)
    pairs, count = np.unique(e, axis=0, return_counts=True)
    return P[np.isin(weld, np.unique(pairs[count == 1]))]

def nearest(A, B):
    """For each point of A, the distance to the closest point of B."""
    out = np.empty(len(A))
    for i in range(0, len(A), 512):
        out[i:i + 512] = np.sqrt(((A[i:i + 512, None, :] - B[None, :, :]) ** 2).sum(2).min(1))
    return out

prims = {int(nd["name"].split("_")[-1]): doc["meshes"][nd["mesh"]]["primitives"] for nd in nodes
         if "mesh" in nd and "tripo_part" in nd.get("name", "")}
torso = np.concatenate([vec3(p["attributes"]["POSITION"]) for p in prims[TORSO]])

for nd in nodes:
    if "mesh" not in nd or "tripo_part" not in nd.get("name", ""): continue
    part = int(nd["name"].split("_")[-1])
    for p in doc["meshes"][nd["mesh"]]["primitives"]:
        J, _ = view(p["attributes"]["JOINTS_0"]); Wraw, kind = view(p["attributes"]["WEIGHTS_0"])
        W = Wraw.astype("f8") if kind == 5126 else Wraw.astype("f8") / np.iinfo(Wraw.dtype).max
        if part in SEGMENTED:
            soft = is_soft(vec2(p["attributes"]["TEXCOORD_0"]))
            D, n_plates, n_soft = plates(vec3(p["attributes"]["POSITION"]), indices(p["indices"]), J, W, soft)
            top = np.argsort(-D, axis=1)[:, :4]; W = np.take_along_axis(D, top, 1); J[:] = np.where(W > 0, top, 0)
            put(Wraw, W / W.sum(1, keepdims=True), kind)
            print(nd["name"], f"{n_plates} rigid plates, {n_soft} rubber vertices blending between them"); continue
        if part not in RIGID and part not in REDIRECT and part not in BANDS: continue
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
        if part in BANDS:
            to, width = BANDS[part]; target = names.index(to)
            P = vec3(p["attributes"]["POSITION"]); rim = open_edge_points(P, indices(p["indices"]))
            seam = rim[nearest(rim, torso) < SEAM_REACH]
            if not len(seam): print(nd["name"], "has no open edge on the torso"); put(Wraw, W / W.sum(1, keepdims=True), kind); continue
            x = np.clip(nearest(P, seam) / width, 0, 1); pull = 1 - x * x * (3 - 2 * x)  # 1 on the seam, 0 past the band
            pull = pull * is_soft(vec2(p["attributes"]["TEXCOORD_0"]))  # only rubber flexes
            for v in np.nonzero(pull > 0)[0]:
                w = dict()
                for b, k in zip(J[v], W[v]): w[int(b)] = w.get(int(b), 0) + k * (1 - pull[v])
                w[target] = w.get(target, 0) + pull[v]
                top = sorted(w.items(), key=lambda kv: -kv[1])[:4]; J[v] = 0; W[v] = 0
                for slot, (b, k) in enumerate(top): J[v, slot] = b; W[v, slot] = k
            print(nd["name"], f"band to {to}: {(pull > 0).sum()} rubber vertices of {len(P)} in the band")
        put(Wraw, W / W.sum(1, keepdims=True), kind)
        if part not in BANDS: print(nd["name"], "rigid to " + RIGID[part] if part in RIGID else "arms and head handed to " + REDIRECT[part][1])
open(dst, "wb").write(buf)
