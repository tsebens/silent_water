"""Shrink-wrap a sphere scaffold onto a Tripo part by casting rays out from the scaffold's centre.
blender -b -P wrap_part.py -- <workdir> <tripo part ids, comma> <cx,cy,cz> <radius> <out stem>
Writes <stem>_s<subdiv>_k<smooth>.npz (v, t in the kiln frame) for a few resolutions and smoothing amounts."""
import sys, json
import numpy as np
import bpy, bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree
a = sys.argv[sys.argv.index("--") + 1:]
sys.path.insert(0, a[0])
import meshio as M
al = json.load(open(f"{a[0]}/out/tripo_align.json"))
parts = M.load(f"{a[0]}/out/tripo_parts.npz")
V, T, off = [], [], 0
for pid in a[1].split(","):
    v, t = parts[f"tripo_part_{pid}"]
    v, t, _ = M.cap_holes(M.tripo_to_kiln(v, al["scale"], al["dx"]), t)
    V.append(v); T.append(t + off); off += len(v)
V, T = np.concatenate(V), np.concatenate(T)
bvh = BVHTree.FromPolygons([Vector(p) for p in V], [tuple(int(i) for i in f) for f in T])
c = Vector([float(x) for x in a[2].split(",")]); r0 = float(a[3])

def far_hit(d):
    """Distance to the outermost surface along d."""
    o, far = c.copy(), None
    for _ in range(12):
        hit = bvh.ray_cast(o, d)
        if hit[0] is None:
            break
        far = (hit[0] - c).length
        o = hit[0] + d * 1e-4
    return far

for sub in (3, 4, 5):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    bm.verts.ensure_lookup_table()
    dirs = [v.co.normalized() for v in bm.verts]
    rad = np.array([far_hit(d) or r0 for d in dirs])
    nb = [[e.other_vert(v).index for e in v.link_edges] for v in bm.verts]
    tris = np.array([[v.index for v in f.verts] for f in bm.faces], np.int32)
    for k in (0, 2, 6):
        r = rad.copy()
        for _ in range(k):                                   # smooth the radius over neighbours
            r = 0.5 * r + 0.5 * np.array([r[n].mean() for n in nb])
        P = np.array([[c.x, c.y, c.z]]) + np.array([[d.x, d.y, d.z] for d in dirs]) * r[:, None]
        np.savez_compressed(f"{a[4]}_s{sub}_k{k}.npz", v=P, t=tris, dirs=np.array([[d.x, d.y, d.z] for d in dirs]), r=r)
    bm.free()
print("wrapped")
