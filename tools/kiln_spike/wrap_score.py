"""Score wrapped meshes against the Tripo part they were wrapped on. python wrap_score.py <tripo ids> <kiln parts npz> <kiln regex> out/wrap/helmet_*.npz"""
import re, sys, glob
import numpy as np
import meshio as M, shaped as S
ids = sys.argv[1].split(",")
d = np.load("out/tripo_vox.npz"); T = np.any([d[f"tripo_part_{p}"] for p in ids], 0)
def report(name, occ, tris):
    print(f"{name:28s} {tris:6d} tris  shared volume {(occ & T).sum() / (occ | T).sum():.3f}  surface gap {S.surface_gap_mm(occ, T):.1f} mm")
occ = np.zeros(M.SHAPE, bool); n = 0
for name, (v, t) in M.load(sys.argv[2]).items():
    if re.match(sys.argv[3], name.replace("Mesh_", "")):
        v2, t2, _ = M.cap_holes(v, t); occ |= M.voxelise(v2, t2)[0]; n += len(t)
report("kiln primitives (before)", occ, n)
for f in sorted(sys.argv[4:]):
    z = np.load(f)
    report(f.split("/")[-1][:-4], M.voxelise(z["v"], z["t"])[0], len(z["t"]))
