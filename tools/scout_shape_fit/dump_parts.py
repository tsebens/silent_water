"""Exploratory: write the meshes of chosen pieces to one JSON for scout_blender_parts.py.
Run (cadkit venv): python dump_parts.py <out.json> [hull] [thruster] [mount] [mirror]   (reads results/*.json)"""
import json
import sys
from pathlib import Path

import numpy as np

import mount as MT
import shape as S
import thruster as TH

HERE = Path(__file__).parent
COLOURS = {"hull": ((0.42, 0.44, 0.46), 0.45), "dome": ((0.45, 0.75, 0.85), 0.15), "duct": ((0.12, 0.12, 0.13), 0.4),
           "deck": ((0.40, 0.42, 0.44), 0.5), "rim": ((0.75, 0.42, 0.12), 0.4),
           "thruster_body": ((0.42, 0.44, 0.46), 0.45), "thruster_nozzle": ((0.10, 0.10, 0.11), 0.4), "thruster_lip": ((0.12, 0.12, 0.13), 0.4),
           "mount_ring": ((0.75, 0.42, 0.12), 0.4), "mount_recess": ((0.015, 0.017, 0.02), 0.8), "mount_frame": ((0.30, 0.32, 0.34), 0.4), "mount_posts": ((0.25, 0.27, 0.29), 0.4)}
FLAT = {"deck", "mount_frame", "mount_posts"}

hull = json.loads((HERE / "results/hull_fit.json").read_text())
P = S.defaults(HERE / "scout_program_6m.yaml")
P.update({k: (np.array(v) if isinstance(v, list) else v) for k, v in hull["shape"].items()})
parts = {}
want = set(sys.argv[2:])
if "hull" in want:
    parts.update(S.build(P, ns=96, na=96))
if "thruster" in want:
    parts.update(TH.build(dict(TH.DEFAULTS, **json.loads((HERE / "results/thruster_fit.json").read_text())["thruster"]), na=64))
if "mount" in want and "hull" in want:      # open the hull skin inside each bay, so the recess shows
    M = dict(MT.DEFAULTS, **json.loads((HERE / "results/mount_fit.json").read_text())["mount"])
    _, o, u, v, n = MT.bay_frame(M, P)
    hv, hq = parts["hull"]
    cen = hv[np.asarray(hq)].mean(axis=1)
    side = np.abs(cen[:, 0])[:, None] * np.array([1.0, 0, 0]) + cen * np.array([0, 1.0, 1.0])     # fold port onto starboard
    dd = side - o
    cut = ((dd @ u) ** 2 + ((dd @ v) / M["ring_v_ratio"]) ** 2 < (M["ring_r"] * M["inner_ratio"] + 0.08) ** 2) & (np.abs(dd @ n) < 0.6)
    parts["hull"] = (hv, np.asarray(hq)[~cut])
if "mount" in want:
    parts.update(MT.build(dict(MT.DEFAULTS, **json.loads((HERE / "results/mount_fit.json").read_text())["mount"]), P, nseg=96))
if "mirror" in want:      # port copies of the starboard thruster and mount
    for k in [k for k in parts if k.startswith(("thruster_", "mount_"))]:
        v, q = parts[k]
        parts[k + "_port"] = (v * np.array([-1.0, 1.0, 1.0]), np.asarray(q)[:, ::-1])
out = {"camera": hull["camera"], "parts": {k: {"verts": np.round(v, 5).tolist(), "quads": np.asarray(q).tolist(),
                                                "colour": COLOURS[k.removesuffix("_port")][0], "rough": COLOURS[k.removesuffix("_port")][1],
                                                "smooth": k.removesuffix("_port") not in FLAT}
                                            for k, (v, q) in parts.items()}}
COLOURS.update({})
Path(sys.argv[1]).write_text(json.dumps(out))
