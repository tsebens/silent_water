"""Fit part groups' dimensions to the Tripo suit by per-part volume overlap. python fit_vox.py <in.json> <out.json> <passes> group [group...]"""
import json, sys, time
import numpy as np
from scipy.optimize import minimize
import suit_vox as SV, suit_params as SP

PARAMS = {
    "torso": [f"{n}_{k}" for n in ("chest", "belly", "pelvis") for k in ("x", "y", "rx", "ry", "rz")],
    "leg": ["hip_y", "hip_z", "knee_x", "knee_y", "knee_z", "ankle_x", "ankle_z", "r_thigh0", "r_thigh1", "r_shin0", "r_shin1",
            "kneepad_d", "boot_len", "boot_h", "boot_w", "boot_x", "thigh_kx", "shin_kx"],
    "helmet": ["helmet_x", "helmet_y", "helmet_r"],
    "pack": ["pack_x", "pack_y", "pack_sx", "pack_sy", "pack_sz", "packtop_h"],
    "nozzle": ["noz_x", "noz_y", "noz_r", "noz_len"],
    "pauldron": ["paul_y", "paul_z", "paul_w", "paul_h", "paul_d", "paul_tilt", "cap_y", "cap_z", "cap_w"],
    "arm": ["sh_x", "sh_y", "sh_z", "el_x", "el_y", "el_z", "wr_x", "wr_y", "wr_z", "r_upper", "r_fore0", "r_fore1", "arm_kx"],
    "hand": ["hand_x", "hand_y", "hand_z", "palm_w", "palm_d"],
}
src, dst, passes, groups = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4:]
P = json.load(open(src))["params"]
lab, near = SV.territories()
names = [k for g in groups for k in PARAMS[g]]
x0 = np.array([P[k] for k in names]); span = np.array([2.0 * SP.SPEC[k][1] for k in names])
fixed = SV.occupancy(SV.all_items(P, [g for g in SV.GROUPS if g not in groups]))
def scores(x):
    Q = dict(P); Q.update(zip(names, x))
    return SV.part_scores(fixed | SV.occupancy(SV.all_items(Q, groups)), lab, near)
mean = lambda s: float(np.mean([r["overlap"] for r in s.values()]))
s0 = scores(x0); best = [1 - mean(s0), x0.copy()]
def f(x):
    v = 1 - mean(scores(x)) + 0.005 * float((((x - x0) / span) ** 2).mean())
    if v < best[0]:
        best[:] = [v, np.array(x)]
    return v
t0 = time.time()
for i in range(passes):
    prev = best[0]
    minimize(f, best[1], method="Powell", bounds=list(zip(x0 - span, x0 + span)), options={"maxiter": 1, "xtol": 1e-3, "ftol": 1e-5})
    print(f"pass {i + 1}: mean overlap {mean(scores(best[1])):.4f} ({time.time() - t0:.0f}s)", flush=True)
    if prev - best[0] < 2e-4:
        break
s1 = scores(best[1])
for g in s0:
    print(f"{g:9s} outline-model overlap {s0[g]['overlap']:.3f} -> {s1[g]['overlap']:.3f}")
P.update({k: round(float(v), 4) for k, v in zip(names, best[1])})
json.dump({"params": P, "vox_proxy": {g: [s0[g]["overlap"], s1[g]["overlap"]] for g in s0}}, open(dst, "w"), indent=1)
