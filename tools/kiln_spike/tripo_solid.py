"""Tripo suit as one filled solid, with each inside voxel owned by the nearest part surface. Avoids capping open parts. (cadkit venv)"""
import json
import numpy as np
from scipy import ndimage as ndi
import meshio as M, suit_vox as SV
al = json.load(open("out/tripo_align.json"))
parts = {k: v for k, v in M.load("out/tripo_parts.npz").items() if k.startswith("tripo_part")}

def shell(v, t, step=0.004):
    """Voxels touched by the surface: sample every triangle on a grid finer than a voxel."""
    occ = np.zeros(M.SHAPE, bool)
    A, B, C = v[t[:, 0]], v[t[:, 1]], v[t[:, 2]]
    n = np.ceil(np.maximum(np.linalg.norm(B - A, axis=1), np.linalg.norm(C - A, axis=1)) / step).astype(int) + 1
    for k in np.unique(n):
        m = n == k
        i, j = np.meshgrid(np.arange(k + 1), np.arange(k + 1), indexing="ij"); keep = i + j <= k
        u, w = i[keep] / k, j[keep] / k
        p = A[m][:, None] + u[None, :, None] * (B[m] - A[m])[:, None] + w[None, :, None] * (C[m] - A[m])[:, None]
        g = np.floor((p.reshape(-1, 3) - M.ORIGIN) / M.H).astype(int)
        g = g[((g >= 0) & (g < M.SHAPE)).all(1)]
        occ[g[:, 0], g[:, 1], g[:, 2]] = True
    return occ

sh = {}
for i, (name, ids) in enumerate(SV.LABELS.items(), 1):
    sh[i] = np.any([shell(M.tripo_to_kiln(parts[f"tripo_part_{p}"][0], al["scale"], al["dx"]), parts[f"tripo_part_{p}"][1]) for p in ids], 0)
surface = np.any(list(sh.values()), 0)
sealed = ndi.binary_closing(surface, iterations=1)
solid = ndi.binary_fill_holes(sealed)
solid = ndi.binary_opening(solid, iterations=1) | surface            # drop slivers the sealing added
dist = np.stack([ndi.distance_transform_edt(~sh[i]) for i in sorted(sh)])
lab = np.where(solid, dist.argmin(0) + 1, 0).astype(np.int8)
np.savez_compressed("out/tripo_lab.npz", lab=lab)
old = np.load("out/tripo_vox.npz")
for i, (name, ids) in enumerate(SV.LABELS.items(), 1):
    capped = np.any([old[f"tripo_part_{p}"] for p in ids], 0).sum() * 1e-3
    print(f"{name:9s} {np.sum(lab == i) * 1e-3:6.1f} L  (capped parts gave {capped:.1f} L)")
print("whole suit", solid.sum() * 1e-3, "L")
