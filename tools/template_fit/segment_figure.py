# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "scikit-image", "trimesh", "pillow", "networkx"]
# ///
"""Split a standing figure's template into body segments, one per bone of the crew skeleton (#2266).

    uv run segment_figure.py <template_dir> <out_dir>

decompose.py finds parts by fitting one shape and looking at what is left. On a figure that fails: one loft along the
height swallows torso, arms and legs together. A figure has a better guide than leftovers: it bends at joints, and
every rigid part must ride on one bone (docs/crew_skeleton.md). So this finds the joints first and cuts the template
there.

The joints come from the template's own shape (frame: feet on Y = 0, front +Z, symmetric about X = 0), read slice by
slice up the height:

- crotch: where the two legs join into one piece;
- hand tips and armpits: the band where the slice is three pieces (arm, torso, arm);
- neck and shoulder height: fixed shares of the height (PROPORTIONS): a suit's collar and hoses hide the neck, and
  its arms run into the trunk above the elbow, so the shape does not show either;
- hip, knee, ankle, elbow and wrist: along the middle line of each leg and arm, at fixed shares of its length (SHARES).

PROPORTIONS and SHARES are first guesses, to be corrected by eye or by the art.

Every filled voxel then goes to the nearest bone, except that arm voxels below the armpit are taken from the slices
(they are separate pieces there, so there is nothing to guess), and whatever lies behind the back between waist and
neck is the backpack: going up the back, it begins where the rearmost surface steps sharply rearward (PACK_STEP_M). Writes joints.json, segments.npz (a label per voxel), segments.glb (the skin coloured by
segment), and lumps/<segment>/solid.npz for the starboard half's segments, in decompose.py's layout, so fit_part.py
can tune a part against one segment.
"""
import argparse
import json
from pathlib import Path

import numpy as np
import trimesh
from scipy import ndimage as ndi
from skimage.measure import label

from template_fit import Grid, load_template, skin

SHARES = {"knee": 0.50, "ankle": 0.88, "elbow": 0.42, "wrist": 0.78}      # along the leg from hip to sole; along the arm from shoulder to fingertip
PROPORTIONS = {"neck": 0.815, "shoulder": 0.745, }        # of the height: the helmet's lower edge, the shoulder joint
PACK_STEP_M = 0.06                    # the back steps at least this far rearward where the pack begins
SEGMENTS = ["head", "chest", "hips", "backpack", "upper_arm", "forearm", "hand", "thigh", "shin", "foot"]
TINT = {"head": (140, 146, 153), "chest": (230, 159, 0), "hips": (86, 180, 233), "backpack": (0, 158, 115), "upper_arm": (240, 228, 66),
        "forearm": (0, 114, 178), "hand": (213, 94, 0), "thigh": (204, 121, 167), "shin": (148, 103, 189), "foot": (140, 86, 75)}


def to_segment(p: np.ndarray, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    ab = b - a
    t = np.clip(((p - a) @ ab) / max(ab @ ab, 1e-12), 0.0, 1.0)
    return np.linalg.norm(p - (a + t[:, None] * ab), axis=1)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("template"); ap.add_argument("out")
    args = ap.parse_args()
    out = Path(args.out); out.mkdir(parents=True, exist_ok=True)
    solid, grid, _ = load_template(Path(args.template))
    nx, ny, nz = solid.shape
    half = nx // 2
    centre = lambda idx: grid.origin + (np.asarray(idx, float) + 0.5) * grid.pitch
    y_of = lambda j: float(grid.origin[1] + (j + 0.5) * grid.pitch)

    # Slice by slice: how many pieces, and which piece each voxel is in.
    pieces = np.zeros(ny, int); labels2d = {}
    for j in range(ny):
        if solid[:, j, :].any():
            lab = label(solid[:, j, :], connectivity=1)
            keep = [k for k in range(1, lab.max() + 1) if (lab == k).sum() >= 12]
            pieces[j] = len(keep); labels2d[j] = (lab, keep)
    filled = np.flatnonzero(pieces)
    sole, crown = filled[0], filled[-1]
    two = np.flatnonzero(pieces == 2)
    crotch = two[two < sole + 0.6 * (crown - sole)].max() + 1                # the legs run as two pieces from the soles up to here
    three = np.flatnonzero((pieces == 3) & (np.arange(ny) > crotch - 0.2 * (crown - sole)))
    runs = np.split(three, np.flatnonzero(np.diff(three) > 3) + 1)
    band = max(runs, key=len)                                                # the longest run of arm, torso, arm
    hand_tip, armpit = band[0], band[-1] + 1
    height = crown - sole
    neck = sole + int(PROPORTIONS["neck"] * height)
    shoulder_j = sole + int(PROPORTIONS["shoulder"] * height)

    # Arm voxels in the band, straight from the slices: the outer pieces.
    arm = np.zeros_like(solid)
    for j in band:
        lab, keep = labels2d[j]
        xs = {k: np.argwhere(lab == k)[:, 0].mean() for k in keep}
        mid = min(keep, key=lambda k: abs(xs[k] - (half - 0.5)))
        for k in keep:
            if k != mid:
                arm[:, j, :] |= lab == k
    # Above the band the arm runs into the trunk. There it is whatever lies outside the arm's inner edge at the top
    # of the band, up to a little above the shoulder joint.
    top = np.argwhere(arm[half:, armpit - 3:armpit, :])
    inner = half + int(np.quantile(top[:, 0], 0.03))
    cap = shoulder_j + int(0.045 * height)
    arm[inner:, armpit:cap, :] = solid[inner:, armpit:cap, :]
    arm[:nx - inner, armpit:cap, :] = solid[:nx - inner, armpit:cap, :]
    # The middle lines, on the starboard (+X) side.
    def midline(mask: np.ndarray, j0: int, j1: int) -> dict[int, np.ndarray]:
        line = {}
        for j in range(j0, j1):
            pts = np.argwhere(mask[half:, j, :])
            if len(pts):
                line[j] = centre([half + pts[:, 0].mean(), j, pts[:, 1].mean()])
        return line

    leg_line = midline(solid, sole, crotch)
    arm_line = midline(arm, hand_tip, cap)
    at = lambda line, j: line[min(line, key=lambda k: abs(k - j))]
    hip = at(leg_line, crotch - 1) + [0, 0.06 * (y_of(crown) - y_of(sole)) * 0.5, 0]
    leg_len = hip[1] - y_of(sole)
    knee = at(leg_line, int((hip[1] - SHARES["knee"] * leg_len - grid.origin[1]) / grid.pitch))
    ankle = at(leg_line, int((hip[1] - SHARES["ankle"] * leg_len - grid.origin[1]) / grid.pitch))
    foot_pts = np.argwhere(solid[half:, sole:int((ankle[1] - grid.origin[1]) / grid.pitch), :])
    toe = centre([half + foot_pts[:, 0].mean(), sole + 6, foot_pts[:, 2].max()])
    shoulder = at(arm_line, shoulder_j)
    tip = at(arm_line, hand_tip)
    along = lambda s: shoulder + (tip - shoulder) * s
    elbow, wrist = at(arm_line, int((along(SHARES["elbow"])[1] - grid.origin[1]) / grid.pitch)), at(arm_line, int((along(SHARES["wrist"])[1] - grid.origin[1]) / grid.pitch))
    waist_y = y_of(crotch) + 0.45 * (y_of(armpit) - y_of(crotch))
    spine_z = float(np.mean([centre([half, j, np.argwhere(solid[half - 4:half + 4, j, :])[:, 1].mean()])[2] for j in range(crotch + 4, crotch + 30)]))
    Y = lambda y: np.array([0.0, y, spine_z])
    joints = {"sole_y": y_of(sole), "crown_y": y_of(crown), "crotch_y": y_of(crotch), "armpit_y": y_of(armpit), "hand_tip_y": y_of(hand_tip),
              "neck_y": y_of(neck), "waist_y": waist_y, "hip": hip, "knee": knee, "ankle": ankle, "toe": toe, "shoulder": shoulder, "elbow": elbow,
              "wrist": wrist, "fingertip": tip}

    # Bones as segments (starboard side; the template is symmetric, so port is the mirror image).
    bones = {"head": (Y(y_of(neck)), Y(y_of(crown))), "chest": (Y(waist_y), Y(y_of(neck))), "hips": (Y(y_of(crotch)), Y(waist_y)),
             "upper_arm": (shoulder, elbow), "forearm": (elbow, wrist), "hand": (wrist, tip),
             "thigh": (hip, knee), "shin": (knee, ankle), "foot": (ankle, toe)}
    idx = np.argwhere(solid[half:]); idx[:, 0] += half
    pts = centre(idx)
    dist = np.stack([to_segment(pts, *bones[n]) for n in bones], axis=1)
    names = list(bones)
    in_arm = arm[idx[:, 0], idx[:, 1], idx[:, 2]]
    arm_cols, body_cols = [names.index(n) for n in ("upper_arm", "forearm", "hand")], [names.index(n) for n in names if n not in ("upper_arm", "forearm", "hand")]
    below = idx[:, 1] < cap
    dist[np.ix_(in_arm, body_cols)] = np.inf                                 # a separate arm piece is arm
    dist[np.ix_(below & ~in_arm, arm_cols)] = np.inf                         # and below the armpit, nothing else is
    leg_cols, trunk_cols = [names.index(n) for n in ("thigh", "shin", "foot")], [names.index(n) for n in ("head", "chest", "hips")]
    dist[np.ix_(idx[:, 1] < crotch, trunk_cols)] = np.inf                    # below the crotch it is leg
    dist[np.ix_(idx[:, 1] >= crotch + int(0.06 * (crown - sole)), leg_cols)] = np.inf
    seg = np.array([SEGMENTS.index(names[i]) for i in dist.argmin(1)])
    # The backpack: behind the back, between waist and neck. The back is where the trunk ends below the pack.
    # Going up the back from the seat, the rearmost surface stays put until the pack begins, where it steps back
    # sharply. The back is the rearmost the trunk reached before that step; the pack is everything behind it from there up.
    span = slice(half - int(0.2 / grid.pitch), half + int(0.2 / grid.pitch))
    rear = np.array([np.argwhere(solid[span, j, :])[:, 1].min() if solid[span, j, :].any() else nz for j in range(ny)])
    back_k, pack_j = nz, None
    for j in range(crotch + int(0.05 * height), neck):
        if rear[j] < back_k - int(PACK_STEP_M / grid.pitch) and back_k < nz:
            pack_j = j; break
        back_k = min(back_k, rear[j])
    back_z = float(grid.origin[2] + back_k * grid.pitch)
    if pack_j is not None:
        trunk = np.isin(seg, [SEGMENTS.index("chest"), SEGMENTS.index("hips"), SEGMENTS.index("head")])
        seg[trunk & (idx[:, 2] < back_k) & (idx[:, 1] >= pack_j)] = SEGMENTS.index("backpack")
        joints["pack_bottom_y"] = y_of(pack_j)
    joints["back_z"] = back_z

    full = np.full(solid.shape, -1, np.int8)
    full[idx[:, 0], idx[:, 1], idx[:, 2]] = seg
    full[:half] = full[half:][::-1]
    np.savez_compressed(out / "segments.npz", segment=full, names=np.array(SEGMENTS))
    (out / "joints.json").write_text(json.dumps({k: (np.round(v, 3).tolist() if isinstance(v, np.ndarray) else round(float(v), 3)) for k, v in joints.items()}, indent=1) + "\n")

    # The skin, coloured by segment, and each segment as its own small template.
    mesh = skin(solid, grid)
    cell = np.clip(np.floor((mesh.triangles_center - mesh.face_normals * grid.pitch * 0.5 - grid.origin) / grid.pitch).astype(int), 0, np.array(solid.shape) - 1)
    face_seg = full[cell[:, 0], cell[:, 1], cell[:, 2]]
    near = ndi.distance_transform_edt(full < 0, return_distances=False, return_indices=True)
    miss = face_seg < 0
    face_seg[miss] = full[tuple(n[cell[miss, 0], cell[miss, 1], cell[miss, 2]] for n in near)]
    mesh.visual.face_colors = np.array([[*TINT[SEGMENTS[s]], 255] for s in face_seg], np.uint8)
    mesh.export(out / "segments.glb")
    report = {}
    for s, name in enumerate(SEGMENTS):
        lump = full == s
        lump[:half] = False
        if name in ("head", "chest", "hips", "backpack"):
            lump = full == s
        if not lump.any():
            continue
        box = ndi.find_objects(lump.astype(np.uint8))[0]
        base = [max(b.start - 12, 0) for b in box]
        sl = tuple(slice(max(b.start - 12, 0), b.stop + 12) for b in box)
        part = lump[sl]
        d = out / "lumps" / name; d.mkdir(parents=True, exist_ok=True)
        lg = Grid(grid.origin + np.array(base) * grid.pitch, part.shape, grid.pitch)
        np.savez_compressed(d / "solid.npz", solid=part, origin=lg.origin, shape=lg.shape, pitch=lg.pitch)
        skin(part, lg).export(d / "skin.glb")
        report[name] = {"volume_litres": round(float(lump.sum() * grid.pitch ** 3 * 1000), 1), "mirrored": name not in ("head", "chest", "hips", "backpack")}
    print(json.dumps({"joints": json.loads((out / "joints.json").read_text()), "segments": report}, indent=1))


if __name__ == "__main__":
    main()
