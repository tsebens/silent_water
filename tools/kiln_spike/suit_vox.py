"""Part-by-part volume comparison of the kiln suit against the Tripo suit's parts (both as 1 cm voxels, kiln frame)."""
import math, re
import numpy as np
import meshio as M
import suit_params as SP

AX = [M.ORIGIN[i] + (np.arange(M.SHAPE[i]) + 0.5) * M.H for i in range(3)]
# group: (Tripo parts on the +z side or centre, kiln part-name pattern, mirrored in the outline model?)
GROUPS = {
    "torso": (["tripo_part_0"], r"^(Chest|Belly|Pelvis|Harness|NeckRing|WaistBelt|NeckHose|HosePort|BellyHose|HipStrap|Vent|Num)", True),
    "helmet": (["tripo_part_5"], r"^(Helmet|CrownRib|Visor|TopLight|LightPod|PodLamp|TopLamp)", True),
    "pack": (["tripo_part_6", "tripo_part_7"], r"^Pack", True),
    "nozzle": (["tripo_part_12", "tripo_part_15"], r"^Nozzle(Neck)?R$", False),
    "pauldron": (["tripo_part_10"], r"^Pauldron(Cap)?R$", False),
    "arm": (["tripo_part_3"], r"^(ShoulderJoint|UpperArm|IdentityBand|ElbowJoint|Forearm|ForearmPlate|Cuff)R$", False),
    "hand": (["tripo_part_9"], r"^(WristSeal|Palm|Finger|Thumb)R\d?$", False),
    "leg": (["tripo_part_2"], r"^(HipJoint|Thigh|ThighBand|ThighPlate|KneeJoint|KneePad|Shin|ShinBand|AnkleRing|Boot|BootSole|BootStrap)R$", False),
}


def _sub(lo, hi):
    idx = []
    for i in range(3):
        a = max(0, int(math.floor((lo[i] - M.ORIGIN[i]) / M.H)) - 1); b = min(M.SHAPE[i], int(math.ceil((hi[i] - M.ORIGIN[i]) / M.H)) + 1)
        idx.append(slice(a, max(a, b)))
    X, Y, Z = np.meshgrid(AX[0][idx[0]], AX[1][idx[1]], AX[2][idx[2]], indexing="ij", sparse=True)
    return tuple(idx), X, Y, Z


def occupancy(items):
    occ = np.zeros(M.SHAPE, bool)
    for it in items:
        k = it[0]
        if k in ("ell", "sph"):
            c = it[1]
            r = it[2] if k == "ell" else ((it[3] if len(it) > 3 else 1.0) * it[2], it[2], it[2])
            sl, X, Y, Z = _sub([c[i] - r[i] for i in range(3)], [c[i] + r[i] for i in range(3)])
            occ[sl] |= ((X - c[0]) / r[0]) ** 2 + ((Y - c[1]) / r[1]) ** 2 + ((Z - c[2]) / r[2]) ** 2 <= 1
        elif k in ("cyl", "cap"):
            a, b, r0, r1 = np.array(it[1], float), np.array(it[2], float), it[3], it[4]
            kx = it[5] if len(it) > 5 else 1.0
            rm = max(r0, r1)
            sl, X, Y, Z = _sub(np.minimum(a, b) - rm, np.maximum(a, b) + rm)
            a2, b2 = a.copy(), b.copy(); a2[0] /= kx; b2[0] /= kx
            d = b2 - a2; L = np.linalg.norm(d); d /= L
            px, py, pz = X / kx - a2[0], Y - a2[1], Z - a2[2]
            t = px * d[0] + py * d[1] + pz * d[2]
            rad2 = (px - t * d[0]) ** 2 + (py - t * d[1]) ** 2 + (pz - t * d[2]) ** 2
            occ[sl] |= (t >= 0) & (t <= L) & (rad2 <= (r0 + (r1 - r0) * t / L) ** 2)
        elif k == "box":
            c, s, tilt = it[1], it[2], math.radians(it[3])
            R = math.hypot(s[1], s[2]) / 2
            sl, X, Y, Z = _sub([c[0] - s[0] / 2, c[1] - R, c[2] - R], [c[0] + s[0] / 2, c[1] + R, c[2] + R])
            dy, dz = Y - c[1], Z - c[2]
            ly = dy * math.cos(tilt) + dz * math.sin(tilt); lz = -dy * math.sin(tilt) + dz * math.cos(tilt)
            occ[sl] |= (np.abs(X - c[0]) <= s[0] / 2) & (np.abs(ly) <= s[1] / 2) & (np.abs(lz) <= s[2] / 2)
    return occ


def group_items(P, group):
    centre, mir = SP.primitives(P)
    out = []
    for lst, is_mir in ((centre, False), (mir, True)):
        cur = None
        for it in lst:
            if it[0] == "grp":
                cur = it[1]; continue
            if cur != group:
                continue
            out.append(it)
            if is_mir and GROUPS[group][2]:
                if it[0] in ("cyl", "cap"):
                    out.append((it[0], (it[1][0], it[1][1], -it[1][2]), (it[2][0], it[2][1], -it[2][2])) + it[3:])
                elif it[0] == "box":
                    out.append(("box", (it[1][0], it[1][1], -it[1][2]), it[2], -it[3]))
                else:
                    out.append((it[0], (it[1][0], it[1][1], -it[1][2])) + it[2:])
    return out


def targets():
    d = np.load("out/tripo_vox.npz")
    return {g: np.any([d[p] for p in spec[0]], 0) for g, spec in GROUPS.items()}


def iou(a, b):
    return float((a & b).sum() / max(1, (a | b).sum()))


def kiln_groups(npz):
    """True voxels of the baked kiln parts, by group."""
    parts = M.load(npz)
    out = {}
    for g, (_, pat, _) in GROUPS.items():
        occ = np.zeros(M.SHAPE, bool)
        for name, (v, t) in parts.items():
            if re.match(pat, name.replace("Mesh_", "")):
                v2, t2, _ = M.cap_holes(v, t)
                occ |= M.voxelise(v2, t2)[0]
        out[g] = occ
    return out


# ---- Split-independent scoring: each Tripo part owns the space nearest to it; kiln volume is credited to that owner.
LABELS = {"torso": [0], "legs": [1, 2], "arms": [3, 4], "helmet": [5], "pack": [6, 7], "hands": [8, 9], "pauldrons": [10, 11], "nozzles": [12, 13, 14, 15]}


def territories():
    from scipy.ndimage import distance_transform_edt
    lab = np.load("out/tripo_lab.npz")["lab"]                        # from tripo_solid.py
    idx = distance_transform_edt(lab == 0, return_indices=True)[1]
    return lab, lab[idx[0], idx[1], idx[2]]


def part_scores(K, lab, near):
    n = len(LABELS) + 1
    inside = lab > 0
    A = np.bincount(lab[inside], minlength=n); I = np.bincount(lab[K & inside], minlength=n); Kc = np.bincount(near[K], minlength=n)
    return {name: {"overlap": float(I[i] / (A[i] + Kc[i] - I[i])), "fill": float(I[i] / A[i]), "spill": float((Kc[i] - I[i]) / max(1, Kc[i])),
                   "kiln_L": Kc[i] * 1e-3, "tripo_L": A[i] * 1e-3} for i, name in enumerate(LABELS, 1)}


def all_items(P, only=None):
    out = []
    for g in GROUPS:
        if only is None or g in only:
            keep = GROUPS[g]
            GROUPS[g] = (keep[0], keep[1], True)                          # both sides
            out += group_items(P, g)
            GROUPS[g] = keep
    return out


def kiln_union(npz):
    occ = np.zeros(M.SHAPE, bool)
    for name, (v, t) in M.load(npz).items():
        v2, t2, _ = M.cap_holes(v, t)
        occ |= M.voxelise(v2, t2)[0]
    return occ
