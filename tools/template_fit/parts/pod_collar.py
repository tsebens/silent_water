"""Thruster pod mount collar, starboard (written from the relief and colour samples around the pod, and render-style image 4; #2262).

A low round boss on the hull's flank that the pod stands on: a flat top a few centimetres proud of the hull, with a
gentle slope down to the hull around it. The top is dark inside and trim-coloured at its lip; the slope is trim. The
volume fitter had folded it into the hull, because it is so shallow.

It is a surface feature, not a free solid. Its heights are measured from the hull under it, so it follows the hull's
curve and always sits flush: `profile` gives the height over the hull at a radius from the collar's axis. The axis
leans up from +X by PITCH_DEG and passes through (y, z) on the flank. Sub frame, metres. The port one is mirrored.
"""
import numpy as np
import trimesh
from scipy.spatial import cKDTree

NAME = "pod_collar"
HOST = "hull/Hull"                  # the solid it sits on
ZONE = {"centre": [1.61, 0.63, -0.67], "radius": 1.3}
INNER = 0.65                        # nearer the axis than this the samples are the pod's own foot, not the collar
SURROUND = 1.03                     # beyond this the samples are plain hull: they give the hull's local fit error
PITCH_DEG = 12.5                    # from the plane of the trim ring
MIRROR = True
SECTORS = 48
COLOUR_EDGE = ("face_radius", "dark", "trim")       # inside this radius the first material, outside it the second
MATERIALS = {"Face": "dark", "Lip": "trim"}

# name: (first guess, low, high, snap step)
PARAMS = {
    "y":           (0.63, 0.61, 0.65, 0.01),     # the centre comes from the trim ring's colour, which is far crisper
    "z":           (-0.67, -0.69, -0.65, 0.01),  # than the relief: the relief may only nudge it
    "top_radius":  (0.84, 0.70, 0.95, 0.01),     # edge of the flat top
    "foot_radius": (0.95, 0.85, 1.10, 0.01),     # where the slope meets the hull
    "height":      (0.04, 0.005, 0.10, 0.005),
    "face_radius": (0.80, 0.65, 0.90, 0.01),     # where dark gives way to trim (set from colour, not relief)
}


def check(p: dict) -> bool:
    return p["foot_radius"] >= p["top_radius"] + 0.03 and p["face_radius"] <= p["top_radius"]


def frame(p: dict) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """A point on the axis, the axis (out of the hull), and two directions across it."""
    t = np.radians(PITCH_DEG)
    axis = np.array([np.cos(t), np.sin(t), 0.0])
    fore = np.array([0.0, 0.0, -1.0])
    return np.array([ZONE["centre"][0], p["y"], p["z"]]), axis, fore, np.cross(axis, fore)


def profile(p: dict, r: np.ndarray) -> np.ndarray:
    """Height over the hull at radius r from the axis: `height` on the top, falling to nothing at the foot."""
    return p["height"] * np.clip((p["foot_radius"] - r) / (p["foot_radius"] - p["top_radius"]), 0, 1)


def build(p: dict, host_points: np.ndarray, host_normals: np.ndarray) -> dict[str, trimesh.Trimesh]:
    """Rings of points laid on the hull and lifted by the profile. The middle is left open: the pod covers it."""
    centre, axis, e1, e2 = frame(p)
    rel = host_points - centre
    near = (rel @ axis > -0.6) & (np.hypot(rel @ e1, rel @ e2) < p["foot_radius"] + 0.1)
    flat = cKDTree(np.c_[rel[near] @ e1, rel[near] @ e2])
    radii = [0.45, p["face_radius"], p["top_radius"], p["foot_radius"]]
    lift = [p["height"], p["height"], p["height"], -0.008]          # the foot is tucked just under the hull's surface
    ang = np.linspace(0, 2 * np.pi, SECTORS, endpoint=False)
    rings = []
    for r, up in zip(radii, lift):
        _, i = flat.query(np.c_[r * np.cos(ang), r * np.sin(ang)], k=12)
        rings.append(host_points[near][i].mean(1) + host_normals[near][i].mean(1) * up)

    def band(a: np.ndarray, b: np.ndarray) -> trimesh.Trimesh:
        n = SECTORS
        j = np.arange(n); k = (j + 1) % n
        faces = np.r_[np.c_[j, k, n + j], np.c_[k, n + k, n + j]]
        m = trimesh.Trimesh(np.r_[a, b], faces, process=False)
        if (m.face_normals @ axis).mean() < 0:
            m.invert()
        return m

    return {"Face": band(rings[0], rings[1]), "Lip": trimesh.util.concatenate([band(rings[1], rings[2]), band(rings[2], rings[3])])}
