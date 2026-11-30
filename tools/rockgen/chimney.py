"""Vent shape generator (chimney mode of the rock generator): active chimneys, dead chimneys and mineral mounds, as GLBs.

    uv run chimney.py <active|dead|mound> [--variant N] [--seed S] [-o out.glb]
    uv run chimney.py --library          # the committed library under assets/decorations/vents and chimney_manifest.json

* ``active``: a cluster of two to five tapering, knobbly spires on a shared low base, a few side spurs on the tallest
  ("black smoker" shapes), 2 to 15 m tall.
* ``dead``: one or two shorter spires with broken (slanted, rounded) tops, a few side spurs, on a small base.
* ``mound``: a low lumpy dome 3 to 10 m across, the thing chimneys stand on.

Every spire is a closed rounded tube (a ring loft with a domed cap at each end), the base and mounds are noise-displaced
ellipsoids, all with shared vertices and smooth normals; nothing has a hard edge, so the angle between the normals of any
edge's two vertices stays under SMOOTH_MAX_DEG (asserted by the tests). Parts overlap rather than being unioned. Chimneys and
mounds also emit convex collision pieces: nodes named ``<name>_p<k>-convcolonly``, which Godot's importer turns into a
StaticBody3D with one convex shape each. No material or plume here; surfaces are named by palette role only.

The same kind, variant and seed always give the same bytes. Frame: origin at the footprint centre on the ground plane, y up.
"""
from __future__ import annotations

import argparse
import json
import struct
from dataclasses import asdict, dataclass
from pathlib import Path

import numpy as np

from rockgen import Mesh, Noise, icosphere, vertex_normals

ROLE_SPIRE = "floor_rock_black"
ROLE_BASE = "floor_rock"

SMOOTH_MAX_DEG = 30.0        # largest angle between the normals of an edge's two vertices
CONVCOL_PIECE_BUDGET = 700   # triangles per collision piece
CONVCOL_MAX_PIECES = 20      # collision pieces per shape


@dataclass(frozen=True)
class Kind:
    name: str
    kind_id: int                    # seed mixing
    size_min: float                 # active/dead: apex height; mound: widest horizontal extent (metres)
    size_max: float
    budget: int                     # triangles in the visible mesh
    spires: tuple[int, int]
    spurs: tuple[int, int]          # on the tallest spire
    broken: bool
    variants: int


KINDS: dict[str, Kind] = {
    "active": Kind("active", 11, 2.0, 15.0, 12000, (2, 5), (2, 4), False, 8),
    "dead": Kind("dead", 12, 1.0, 6.0, 5500, (1, 2), (0, 1), True, 6),
    "mound": Kind("mound", 13, 3.0, 10.0, 3000, (0, 0), (0, 0), False, 6),
}


# --- parts ---------------------------------------------------------------------------------------------------------

def _frame(d: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Two unit vectors u, w with u x w = d."""
    ref = np.array([1.0, 0.0, 0.0]) if abs(d[0]) < 0.9 else np.array([0.0, 0.0, 1.0])
    u = np.cross(ref, d)
    u /= np.linalg.norm(u)
    return u, np.cross(d, u)


def _smoothstep(a: float, b: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


CAP_STEPS = 7


def _cap_angles(radius: float, height: float) -> list[float]:
    """Ellipse parameters (0 at the wall, pi/2 at the pole, both excluded) of cap rings whose normals turn evenly."""
    out = []
    for k in range(CAP_STEPS, 0, -1):
        n = np.pi / 2 * k / (CAP_STEPS + 1)
        out.append(float(np.arctan2(height, radius * np.tan(n))))
    return out


@dataclass
class Vent:
    name: str
    visual: Mesh
    pieces: list[Mesh]               # convex collision pieces


@dataclass
class Tube:
    verts: np.ndarray
    tris: np.ndarray
    rings: list[np.ndarray]          # vertex indices of each ring, bottom to top
    poles: tuple[int, int]           # bottom, top


def make_tube(base: np.ndarray, d: np.ndarray, length: float, r_bottom: float, r_top: float, cap_bottom: float,
              cap_top: float, noise: Noise, knob: float, seg: int, body_rings: int, flare: float = 0.0,
              tilt: float = 0.0) -> Tube:
    """A closed tube along axis d from ``base``: radius tapers from r_bottom to r_top (plus an optional foot flare), each end
    closed by a quarter-ellipse dome. ``knob`` is the radial displacement as a fraction of the radius; ``tilt`` shears the
    top into a slanted break."""
    u, w = _frame(d)
    # (s, radius) profile rings, bottom pole and top pole excluded. Cap rings are spaced by equal turns of the surface
    # normal (not of the ellipse parameter), so even a flat cap keeps its normals changing gradually.
    prof: list[tuple[float, float]] = []
    for phi in _cap_angles(r_bottom * (1 + flare), cap_bottom):
        prof.append((-cap_bottom * np.sin(phi), r_bottom * (1 + flare) * np.cos(phi)))
    prof.reverse()
    for i in range(body_rings + 1):
        t = i / body_rings
        t = t - 0.8 * np.sin(2 * np.pi * t) / (2 * np.pi)       # rings bunch up toward both ends, where the caps are
        fu = min(1.0, t * length / (3.0 * r_bottom))
        r = (r_top + (r_bottom - r_top) * (1 - t * t * (3 - 2 * t)) + r_bottom * flare * (1 - fu * fu * (3 - 2 * fu)))   # flat at both ends
        prof.append((t * length, r))
    for phi in _cap_angles(r_top, cap_top):
        prof.append((length + cap_top * np.sin(phi), r_top * np.cos(phi)))
    theta = np.arange(seg) * 2 * np.pi / seg
    radial = np.cos(theta)[:, None] * u + np.sin(theta)[:, None] * w          # (seg, 3)
    verts: list[np.ndarray] = []
    rings: list[np.ndarray] = []
    for s, r in prof:
        centre = base + d * s
        dirs = radial
        p0 = centre + dirs * r
        disp = 1 + 2 * knob * noise.fbm(p0 * (0.4 / max(r_bottom, 0.3)), 2)
        pts = centre + dirs * (r * disp)[:, None]
        if tilt:
            sh = tilt * (r * np.cos(theta)) * float(_smoothstep(0.7, 1.0, np.array([s / length]))[0])
            pts = pts + d * sh[:, None]
        rings.append(np.arange(len(verts), len(verts) + seg))
        verts.extend(pts)
    bottom = len(verts)
    verts.append(base - d * cap_bottom)
    top = bottom + 1
    verts.append(base + d * (length + cap_top))
    tris: list[tuple[int, int, int]] = []
    for ra, rb in zip(rings[:-1], rings[1:]):
        for j in range(seg):
            j2 = (j + 1) % seg
            a, b, c, e = ra[j], ra[j2], rb[j], rb[j2]
            tris += [(a, b, c), (b, e, c)]
    for j in range(seg):
        j2 = (j + 1) % seg
        tris.append((rings[-1][j], rings[-1][j2], top))
        tris.append((rings[0][j2], rings[0][j], bottom))
    return Tube(np.array(verts), np.array(tris, dtype=np.int64), rings, (bottom, top))


def _loft(rings: list[np.ndarray], bottom: np.ndarray, top: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Closed mesh of rings (each (seg, 3), bottom to top, counter-clockwise seen from above) and two pole points."""
    seg = len(rings[0])
    verts = np.vstack(rings + [bottom[None], top[None]])
    tris: list[tuple[int, int, int]] = []
    for i in range(len(rings) - 1):
        for j in range(seg):
            j2 = (j + 1) % seg
            a, b, c, e = i * seg + j, i * seg + j2, (i + 1) * seg + j, (i + 1) * seg + j2
            tris += [(a, b, c), (b, e, c)]
    bi, ti, last = len(rings) * seg, len(rings) * seg + 1, (len(rings) - 1) * seg
    for j in range(seg):
        j2 = (j + 1) % seg
        tris.append((last + j, last + j2, ti))
        tris.append((j2, j, bi))
    return verts, np.array(tris, dtype=np.int64)


def make_dome(centre: np.ndarray, radii: np.ndarray, noise: Noise, amp: float, freq: float, seg: int) -> tuple[np.ndarray, np.ndarray]:
    """A noise-displaced ellipsoid, rings spaced by equal turns of the surface normal so a flat dome stays smooth."""
    steps = 17
    psis = [float(np.arctan2(radii[0] * np.sin(n), radii[1] * np.cos(n))) for n in np.linspace(np.pi, 0, steps + 2)[1:-1]]
    theta = np.arange(seg) * 2 * np.pi / seg
    rings = []
    for psi in psis:
        dirs = np.stack([np.sin(psi) * np.sin(theta), np.full(seg, np.cos(psi)), np.sin(psi) * np.cos(theta)], 1)
        # the rim (and the part below ground) is thin and steep, so lumps fade out toward it
        disp = 1 + 2 * amp * (0.2 + 0.8 * abs(np.cos(psi))) * noise.fbm(dirs * freq, 2)
        rings.append(centre + dirs * radii * disp[:, None])
    return _loft(rings, centre - np.array([0, radii[1], 0]), centre + np.array([0, radii[1], 0]))


def hull_piece(tube: Tube, lo: int, hi: int) -> Mesh:
    """A coarse closed loft of tube rings lo..hi (inclusive): the point set Godot turns into one convex shape."""
    ring_ids = tube.rings[lo:hi + 1]
    seg = len(ring_ids[0])
    pick = list(range(0, seg, 2))
    verts = [tube.verts[r[pick]] for r in ring_ids]
    n = len(pick)
    v = np.vstack(verts)
    tris: list[tuple[int, int, int]] = []
    for i in range(len(ring_ids) - 1):
        for j in range(n):
            j2 = (j + 1) % n
            a, b, c, e = i * n + j, i * n + j2, (i + 1) * n + j, (i + 1) * n + j2
            tris += [(a, b, c), (b, e, c)]
    cb, ct = len(v), len(v) + 1
    v = np.vstack([v, v[:n].mean(axis=0), v[-n:].mean(axis=0)])
    last = (len(ring_ids) - 1) * n
    for j in range(n):
        j2 = (j + 1) % n
        tris.append((last + j, last + j2, ct))
        tris.append((j2, j, cb))
    return Mesh(v, np.array(tris, dtype=np.int64), [ROLE_SPIRE] * len(tris))


def merge(parts: list[tuple[np.ndarray, np.ndarray, str]]) -> Mesh:
    verts, tris, roles, off = [], [], [], 0
    for v, t, role in parts:
        verts.append(v)
        tris.append(t + off)
        roles += [role] * len(t)
        off += len(v)
    return Mesh(np.vstack(verts), np.vstack(tris), roles)


# --- shapes --------------------------------------------------------------------------------------------------------

def _spire_radius(h: float) -> float:
    return 0.22 + 0.055 * h


def make_vent(kind: str, variant: int, seed: int = 0) -> Vent:
    k = KINDS[kind]
    rng = np.random.default_rng(np.random.SeedSequence([k.kind_id, variant, seed]))
    noise = Noise(rng)
    name = f"vent_{kind}_{variant:02d}"
    if kind == "mound":
        return _make_mound(k, name, rng, noise, variant)
    # the size is drawn from variant's own stratum of the range, so a library covers it end to end
    lo, hi = k.size_min + 0.1, k.size_max - 0.4
    stratum = (hi - lo) / k.variants
    height = float(lo + stratum * (variant + rng.uniform(0.1, 0.9)))
    count = int(rng.integers(k.spires[0], k.spires[1] + 1))
    parts: list[tuple[np.ndarray, np.ndarray, str]] = []
    tubes: list[Tube] = []
    heights = [height] + [height * float(rng.uniform(0.4, 0.85)) for _ in range(count - 1)]
    r_main = _spire_radius(height)
    spread = 0.0
    xz: list[np.ndarray] = [np.zeros(2)]
    for i in range(1, count):
        r_i = _spire_radius(heights[i])
        a = 2 * np.pi * (i - 1) / max(1, count - 1) + float(rng.uniform(-0.5, 0.5))
        dist = (r_main + r_i) * float(rng.uniform(0.85, 1.3))
        xz.append(np.array([np.cos(a), np.sin(a)]) * dist)
        spread = max(spread, dist + r_i)
    spread = max(spread, r_main)
    for i in range(count):
        h = heights[i]
        r0 = _spire_radius(h)
        lean = float(np.radians(rng.uniform(0.0, 6.0 if i == 0 else 9.0)))
        az = float(rng.uniform(0, 2 * np.pi))
        d = np.array([np.sin(lean) * np.cos(az), np.cos(lean), np.sin(lean) * np.sin(az)])
        base = np.array([xz[i][0], 0.0, xz[i][1]])
        if k.broken:
            # a stump: thick, truncated well before the taper finishes, with a slanted rounded break
            length = (h - 0.35 * r0) / np.cos(lean)
            r_top, cap_top = r0 * float(rng.uniform(0.55, 0.7)), r0 * 0.3
            tilt = float(rng.uniform(0.25, 0.55)) * float(rng.choice([-1.0, 1.0]))
        else:
            cap_top = r0 * 0.22
            length = (h - cap_top) / np.cos(lean)
            r_top, tilt = r0 * float(rng.uniform(0.2, 0.3)), 0.0
        seg = int(np.clip(round(2 * np.pi * r0 / 0.4), 20, 32))
        body = max(10, int(np.ceil(length / (0.32 + 0.1 * r0))))
        t = make_tube(base - d * 0.0, d, length, r0, r_top, r0 * 0.6, cap_top, noise, 0.1 if i == 0 else 0.08, seg, body,
                      flare=0.35, tilt=tilt)
        tubes.append(t)
        parts.append((t.verts, t.tris, ROLE_SPIRE))
        if i == 0:
            nspur = int(rng.integers(k.spurs[0], k.spurs[1] + 1))
            for _ in range(nspur):
                f = float(rng.uniform(0.25, 0.7))
                root = base + d * (f * length)
                r_here = r0 + (r_top - r0) * f ** 0.8
                tilt_sp = float(np.radians(rng.uniform(50, 72)))
                saz = float(rng.uniform(0, 2 * np.pi))
                sd = np.array([np.sin(tilt_sp) * np.cos(saz), np.cos(tilt_sp), np.sin(tilt_sp) * np.sin(saz)])
                slen = r_here * 1.6 / np.sin(tilt_sp) + h * float(rng.uniform(0.1, 0.2))
                sr = r_here * float(rng.uniform(0.38, 0.5))
                sseg = int(np.clip(round(2 * np.pi * sr / 0.3), 18, 22))
                sp = make_tube(root, sd, slen, sr, sr * 0.3, sr, sr * 0.3, noise, 0.08, sseg, max(8, int(slen / 0.28)))
                parts.append((sp.verts, sp.tris, ROLE_SPIRE))
    # shared base: a low lumpy dome under the whole cluster, which is what the spires stand on
    centre_xz = np.mean(xz, axis=0)
    rad = (spread + r_main * 0.5) * float(rng.uniform(1.0, 1.15))
    rad = max(rad, 0.9)
    cy = -0.06 * rad
    bv, bf = make_dome(np.array([centre_xz[0], cy, centre_xz[1]]), np.array([rad, rad * float(rng.uniform(0.24, 0.32)), rad * float(rng.uniform(0.85, 1.0))]),
                       noise, 0.05, 1.6, int(np.clip(round(2 * np.pi * rad / 0.5), 24, 56)))
    parts.append((bv, bf, ROLE_BASE))
    visual = merge(parts)
    pieces = _spire_pieces(tubes) + [_dome_hull(centre_xz[0], cy, centre_xz[1], rad, bv)]
    return Vent(name, visual, pieces)


def _spire_pieces(tubes: list[Tube]) -> list[Mesh]:
    out: list[Mesh] = []
    for t in tubes:
        n = len(t.rings)
        cuts = [0, n // 3, 2 * n // 3, n - 1]
        for a, b in zip(cuts[:-1], cuts[1:]):
            out.append(hull_piece(t, a, min(n - 1, b + 1)))
    return out


def _dome_hull(cx: float, cy: float, cz: float, rad: float, dome_verts: np.ndarray) -> Mesh:
    """Convex piece for a dome: its own vertices above 0.4 m below ground, clamped so the hull sits on the ground."""
    dirs, faces = icosphere(2)
    ext = dome_verts.max(axis=0) - dome_verts.min(axis=0)
    mid = (dome_verts.max(axis=0) + dome_verts.min(axis=0)) / 2
    v = mid + dirs * (ext / 2) * 0.96
    v[:, 1] = np.maximum(v[:, 1], -0.05 * max(rad, 1.0))
    return Mesh(v, faces, [ROLE_BASE] * len(faces))


def _make_mound(k: Kind, name: str, rng: np.random.Generator, noise: Noise, variant: int) -> Vent:
    lo, hi = k.size_min + 0.15, k.size_max - 0.6
    stratum = (hi - lo) / k.variants
    width = float(lo + stratum * (variant + rng.uniform(0.1, 0.9)))
    h = width * float(rng.uniform(0.17, 0.24))
    ax = np.array([width / 2, h, width / 2 * float(rng.uniform(0.8, 1.0))])
    # lumps displace by up to ~amp of the radius, so leave room inside the stated width
    centre = np.array([0.0, -0.3 * h, 0.0])
    v, f = make_dome(centre, ax, noise, 0.05, 1.6, int(np.clip(round(np.pi * width / 0.5), 24, 56)))
    visual = Mesh(v, f, [ROLE_BASE] * len(f))
    return Vent(name, visual, [_dome_hull(0, 0, 0, width / 2, v)])


# --- GLB -----------------------------------------------------------------------------------------------------------

def write_glb(visual_name: str, visual: Mesh, pieces: list[Mesh], path: Path) -> None:
    buf = bytearray()
    views: list[dict] = []
    accessors: list[dict] = []
    meshes: list[dict] = []
    nodes: list[dict] = []
    materials: list[dict] = []
    mat_index: dict[str, int] = {}

    def add(arr: np.ndarray, kind: str, comp: int, target: int, bounds: bool = False) -> int:
        while len(buf) % 4:
            buf.append(0)
        data = arr.tobytes()
        views.append({"buffer": 0, "byteOffset": len(buf), "byteLength": len(data), "target": target})
        buf.extend(data)
        acc = {"bufferView": len(views) - 1, "componentType": comp, "count": int(arr.shape[0]), "type": kind}
        if bounds:
            acc["min"], acc["max"] = [float(x) for x in arr.min(axis=0)], [float(x) for x in arr.max(axis=0)]
        accessors.append(acc)
        return len(accessors) - 1

    named = [(visual_name, visual)] + [(f"{visual_name}_p{i}-convcolonly", m) for i, m in enumerate(pieces)]
    for name, m in named:
        pos = m.verts.astype(np.float32)
        nrm = vertex_normals(m).astype(np.float32)
        pa, na = add(pos, "VEC3", 5126, 34962, True), add(nrm, "VEC3", 5126, 34962)
        prims = []
        for role in dict.fromkeys(m.roles):
            if role not in mat_index:
                mat_index[role] = len(materials)
                materials.append({"name": role, "pbrMetallicRoughness": {"baseColorFactor": [1, 1, 1, 1],
                                                                          "metallicFactor": 0.0, "roughnessFactor": 1.0}})
            sel = m.tris[np.array([r == role for r in m.roles])].astype(np.uint32)
            prims.append({"attributes": {"POSITION": pa, "NORMAL": na}, "indices": add(sel.reshape(-1), "SCALAR", 5125, 34963),
                          "material": mat_index[role]})
        meshes.append({"name": name, "primitives": prims})
        nodes.append({"name": name, "mesh": len(meshes) - 1})
    doc = {"asset": {"version": "2.0", "generator": "tools/rockgen/chimney.py"},
           "scene": 0, "scenes": [{"name": visual_name, "nodes": list(range(len(nodes)))}],
           "nodes": nodes, "meshes": meshes, "materials": materials, "accessors": accessors, "bufferViews": views,
           "buffers": [{"byteLength": len(buf)}]}
    js = json.dumps(doc, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    buf.extend(b"\0" * (-len(buf) % 4))
    total = 12 + 8 + len(js) + 8 + len(buf)
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, total))
        f.write(struct.pack("<I4s", len(js), b"JSON") + js)
        f.write(struct.pack("<I4s", len(buf), b"BIN\0") + bytes(buf))


# --- the committed library -----------------------------------------------------------------------------------------

LIBRARY_SEED = 0
HERE = Path(__file__).resolve().parent
DEFAULT_OUT = HERE.parent.parent / "assets" / "decorations" / "vents"
DEFAULT_MANIFEST = HERE / "chimney_manifest.json"
REVIEW_SHEET = "review/shapes.png"


def file_name(kind: str, variant: int) -> str:
    return f"vent_{kind}_{variant:02d}.glb"


def entries() -> list[dict]:
    return [{"kind": kind, "variant": v, "seed": LIBRARY_SEED, "file": file_name(kind, v), "parameters": asdict(k)}
            for kind, k in KINDS.items() for v in range(k.variants)]


def build(out: Path, manifest: Path) -> None:
    items = entries()
    for e in items:
        vent = make_vent(e["kind"], e["variant"], e["seed"])
        write_glb(vent.name, vent.visual, vent.pieces, out / e["file"])
        e["triangles"] = len(vent.visual.tris)
        e["collision_pieces"] = len(vent.pieces)
    files = [e["file"] for e in items] + [REVIEW_SHEET]
    manifest.write_text(json.dumps({"seed": LIBRARY_SEED, "files": files, "entries": items}, indent=1) + "\n")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("kind", nargs="?", choices=sorted(KINDS))
    ap.add_argument("--variant", type=int, default=0)
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("-o", "--out", type=Path)
    ap.add_argument("--library", action="store_true", help="write the whole library and its manifest")
    a = ap.parse_args()
    if a.library:
        build(DEFAULT_OUT, DEFAULT_MANIFEST)
        print(f"wrote {len(entries())} vent shapes to {DEFAULT_OUT}")
        return
    if not a.kind:
        ap.error("give a kind or --library")
    v = make_vent(a.kind, a.variant, a.seed)
    out = a.out or Path(f"{v.name}.glb")
    write_glb(v.name, v.visual, v.pieces, out)
    print(f"wrote {out} ({len(v.visual.tris)} triangles, {len(v.pieces)} collision pieces)")


if __name__ == "__main__":
    main()
