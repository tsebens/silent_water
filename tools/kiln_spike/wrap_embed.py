"""Turn a wrapped helmet into data for the kiln program: vertices, shell faces, visor faces. python wrap_embed.py <wrap.npz> <out.json> (cadkit venv)"""
import json, sys
import numpy as np
from scipy.optimize import least_squares
z = np.load(sys.argv[1]); v, t, dirs = z["v"], z["t"], z["dirs"]
c = v.mean(0)
# The visor is the smooth bubble at the front: fit a sphere to the forward-facing vertices, keep what lies on it.
front = dirs[:, 0] > 0.55
f = lambda p: np.linalg.norm(v[front] - p[:3], axis=1) - p[3]
s = least_squares(f, [c[0], c[1], c[2], 0.2], loss="soft_l1", f_scale=0.003).x
on = (np.abs(np.linalg.norm(v - s[:3], axis=1) - s[3]) < 0.004) & (dirs[:, 0] > 0.15)
face_on = on[t].all(1)
# keep the one connected patch that contains the most forward face
adj = {}
for i, tri in enumerate(t):
    for a, b in ((tri[0], tri[1]), (tri[1], tri[2]), (tri[2], tri[0])):
        adj.setdefault((min(a, b), max(a, b)), []).append(i)
nbr = [[] for _ in t]
for fs in adj.values():
    if len(fs) == 2:
        nbr[fs[0]].append(fs[1]); nbr[fs[1]].append(fs[0])
seed = int(np.argmax(np.where(face_on, v[t].mean(1)[:, 0], -9)))
keep, stack = {seed}, [seed]
while stack:
    for j in nbr[stack.pop()]:
        if face_on[j] and j not in keep:
            keep.add(j); stack.append(j)
vis = np.zeros(len(t), bool); vis[list(keep)] = True
print(f"visor sphere centre {s[:3].round(3)} radius {s[3]:.3f}; {vis.sum()} of {len(t)} faces are visor")
def sub(mask):
    """Kiln's meshGeo rejects vertices no face uses, so each sub-mesh carries only its own."""
    f = t[mask]; used = np.unique(f); remap = -np.ones(len(v), int); remap[used] = np.arange(len(used))
    return {"v": [round(float(x), 4) for x in v[used].reshape(-1)], "t": remap[f].reshape(-1).tolist()}
json.dump({"shell": sub(~vis), "visor": sub(vis)}, open(sys.argv[2], "w"), separators=(",", ":"))
