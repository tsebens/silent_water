"""Exploratory: the scout shell in Blender, with a camera matched to assets/media/render_style/style_4_cinematic.png.

Run: blender -b -P scout_blender.py -- <program.yaml> <out_dir> [variant]
  variant "base": the shape straight from the program (the side-profile trace).
  variant "hd":   the same, with the HD dict's adjustments applied to fit the cinematic art.
Writes <out_dir>/blender_<variant>.png (transparent background) and .blend.

Blender frame: X aft (the sub's z), Y starboard (the sub's x), Z up (the sub's y).
"""
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Vector

N_SECTIONS = 72
N_AROUND = 72

# Camera for style_4_cinematic.png: off the starboard bow, a little above the roof line.
CAMERA = {
    "azimuth_deg": 36.0,      # from broadside toward the bow
    "elevation_deg": 7.0,
    "distance_m": 22.0,
    "shift_x": -0.042,        # slides the view sideways (fraction of the frame width)
    "shift_y": 0.0,
    "focal_mm": 50.0,
    "target": (-0.6, 0.0, -0.2),   # Blender frame
    "res": (1376, 768),
}

# Adjustments that fit the cinematic art (applied only for the "hd" variant). Filled in by comparing overlays.
HD = {
    "stations": None,                 # replacement profile rows [z, top, bottom, half_w, frac], or None to keep the program's
    "forward_compress": (0.93, 0.74), # (pivot z, factor): stations forward of the pivot move toward it, shortening the body
    "dome_cap_depth_m": 1.6,          # close to a hemisphere
    "dome_diameter_m": 3.4,
    "dome_centre_y": None,
    "roof_deck": (-1.2, 7.1, 1.25, 3.05, 0.6),   # (z0, z1, half_width, top_y, thickness): the flat deck aft of the hump
    "duct": (1.03, 5.25, 2.4, 1.9),   # (centre_y, z_front, outer_diameter, length)
}


def parse(path: Path) -> dict:
    out, cur = {}, None
    for raw in path.read_text().splitlines():
        line = raw.split("#", 1)[0].rstrip()
        if not line.strip():
            continue
        if not line.startswith(" "):
            cur = out.setdefault(line.rstrip(":").strip(), {})
            continue
        k, v = line.strip().split(":", 1)
        v = v.strip()
        if v.startswith("["):
            try:
                cur[k] = eval(v, {})
            except NameError:
                cur[k] = v
        else:
            try:
                cur[k] = float(v)
            except ValueError:
                cur[k] = v
    return out


def pchip(x: np.ndarray, y: np.ndarray, xi: np.ndarray) -> np.ndarray:
    """Shape-preserving cubic (Fritsch-Carlson): never overshoots the data."""
    h = np.diff(x)
    d = np.diff(y) / h
    m = np.zeros_like(y)
    m[0], m[-1] = d[0], d[-1]
    for i in range(1, len(x) - 1):
        if d[i - 1] * d[i] > 0:
            w1, w2 = 2 * h[i] + h[i - 1], h[i] + 2 * h[i - 1]
            m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i])
    idx = np.clip(np.searchsorted(x, xi) - 1, 0, len(x) - 2)
    t = (xi - x[idx]) / h[idx]
    h00, h10 = 2 * t**3 - 3 * t**2 + 1, t**3 - 2 * t**2 + t
    h01, h11 = -2 * t**3 + 3 * t**2, t**3 - t**2
    return h00 * y[idx] + h10 * h[idx] * m[idx] + h01 * y[idx + 1] + h11 * h[idx] * m[idx + 1]


def stations(p: dict, hd: bool) -> np.ndarray:
    if hd and HD["stations"] is not None:
        return np.array(HD["stations"], dtype=float)
    keys = sorted(p["profile"], key=lambda k: p["profile"][k][0])
    st = np.array([list(p["profile"][k]) + [p["section"][k]] for k in keys], dtype=float)
    if hd and HD["forward_compress"]:
        pivot, k = HD["forward_compress"]
        fwd = st[:, 0] < pivot
        st[fwd, 0] = pivot - (pivot - st[fwd, 0]) * k
    return st


def new_object(name: str, verts, faces, colour, smooth=True, rough=0.5):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    if smooth:
        for poly in me.polygons:
            poly.use_smooth = len(poly.vertices) <= 4
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*colour, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    me.materials.append(mat)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def hull(st: np.ndarray, n: float):
    zs = np.linspace(st[0, 0], st[-1, 0], N_SECTIONS)
    top, bot, hw, fr = (pchip(st[:, 0], st[:, i], zs) for i in (1, 2, 3, 4))
    verts, faces = [], []
    for z, t, b, w, f in zip(zs, top, bot, hw, fr):
        yw = b + f * (t - b)
        for j in range(N_AROUND):
            a = 2 * math.pi * j / N_AROUND
            c, s = math.cos(a), math.sin(a)
            x = w * math.copysign(abs(c) ** (2 / n), c)
            y = yw + (t - yw if s >= 0 else yw - b) * math.copysign(abs(s) ** (2 / n), s)
            verts.append((z, x, y))
    for i in range(N_SECTIONS - 1):
        for j in range(N_AROUND):
            a, b2 = i * N_AROUND + j, i * N_AROUND + (j + 1) % N_AROUND
            faces.append((a, b2, b2 + N_AROUND, a + N_AROUND))
    faces.append(tuple(range(N_AROUND)))
    faces.append(tuple(range((N_SECTIONS - 1) * N_AROUND, N_SECTIONS * N_AROUND)))
    return new_object("Hull", verts, faces, (0.42, 0.44, 0.46), rough=0.45)


def dome(ring_z: float, cy: float, diameter: float, depth: float):
    a = diameter / 2
    r = (a * a + depth * depth) / (2 * depth)
    cz = ring_z - depth + r
    phi_max = math.asin(min(1.0, a / r)) if depth <= r else math.pi - math.asin(a / r)
    rings, seg = 24, 64
    verts, faces = [(cz - r, 0.0, cy)], []
    for i in range(1, rings + 1):
        ph = phi_max * i / rings
        for j in range(seg):
            th = 2 * math.pi * j / seg
            verts.append((cz - r * math.cos(ph), r * math.sin(ph) * math.cos(th), cy + r * math.sin(ph) * math.sin(th)))
    for j in range(seg):
        faces.append((0, 1 + j, 1 + (j + 1) % seg))
    for i in range(rings - 1):
        for j in range(seg):
            a0, b0 = 1 + i * seg + j, 1 + i * seg + (j + 1) % seg
            faces.append((a0, b0, b0 + seg, a0 + seg))
    return new_object("Dome", verts, faces, (0.45, 0.75, 0.85), rough=0.15)


def tube(name, z0, z1, cy, ro, ri, colour):
    seg = 64
    verts, faces = [], []
    for z in (z0, z1):
        for r in (ro, ri):
            for j in range(seg):
                th = 2 * math.pi * j / seg
                verts.append((z, r * math.cos(th), cy + r * math.sin(th)))
    for j in range(seg):
        k = (j + 1) % seg
        faces += [(j, k, 2 * seg + k, 2 * seg + j), (seg + j, seg + k, 3 * seg + k, 3 * seg + j),
                  (j, k, seg + k, seg + j), (2 * seg + j, 2 * seg + k, 3 * seg + k, 3 * seg + j)]
    return new_object(name, verts, faces, colour, rough=0.4)


def box(name, z0, z1, hw, y0, y1, colour):
    v = [(z, x, y) for z in (z0, z1) for x in (-hw, hw) for y in (y0, y1)]
    f = [(0, 1, 3, 2), (4, 5, 7, 6), (0, 1, 5, 4), (2, 3, 7, 6), (0, 2, 6, 4), (1, 3, 7, 5)]
    return new_object(name, v, f, colour, smooth=False)


def main() -> None:
    args = sys.argv[sys.argv.index("--") + 1:]
    prog, out = Path(args[0]), Path(args[1])
    variant = args[2] if len(args) > 2 else "base"
    hd = variant == "hd"
    out.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    p = parse(prog)

    st = stations(p, hd)
    hull(st, float(p["envelope"]["section_exponent"]))
    d = p["dome"]
    dome(st[0, 0],
         HD["dome_centre_y"] if hd and HD["dome_centre_y"] is not None else float(d["ring_centre"][1]),
         HD["dome_diameter_m"] if hd and HD["dome_diameter_m"] else float(d["diameter_m"]),
         HD["dome_cap_depth_m"] if hd and HD["dome_cap_depth_m"] else float(d["cap_depth_m"]))
    sd = p["stern_duct"]
    if hd and HD["duct"]:
        cy, z0, od, ln = HD["duct"]
    else:
        cy, z0, od, ln = float(sd["centre"][1]), float(sd["centre"][2]), float(sd["outer_diameter_m"]), float(sd["length_m"])
    tube("Duct", z0, z0 + ln, cy, od / 2, od / 2 - 0.15, (0.12, 0.12, 0.13))
    if hd and HD["roof_deck"]:
        z0, z1, hw, top, th = HD["roof_deck"]
        box("RoofDeck", z0, z1, hw, top - th, top, (0.40, 0.42, 0.44))

    scene = bpy.context.scene
    cam_data = bpy.data.cameras.new("Cam")
    cam_data.lens = CAMERA["focal_mm"]
    cam_data.shift_x, cam_data.shift_y = CAMERA["shift_x"], CAMERA["shift_y"]
    cam = bpy.data.objects.new("Cam", cam_data)
    scene.collection.objects.link(cam)
    az, el = math.radians(CAMERA["azimuth_deg"]), math.radians(CAMERA["elevation_deg"])
    tgt = Vector(CAMERA["target"])
    cam.location = tgt + CAMERA["distance_m"] * Vector((-math.sin(az) * math.cos(el), math.cos(az) * math.cos(el), math.sin(el)))
    cam.rotation_euler = (tgt - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam

    sun_data = bpy.data.lights.new("Key", "SUN")
    sun_data.energy = 3.0
    sun = bpy.data.objects.new("Key", sun_data)
    scene.collection.objects.link(sun)
    sun.rotation_euler = (Vector((0.3, -0.5, -0.8))).to_track_quat("-Z", "Y").to_euler()
    world = bpy.data.worlds.new("W")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.25, 0.3, 0.35, 1.0)
    scene.world = world

    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 24
    scene.render.film_transparent = True
    scene.render.resolution_x, scene.render.resolution_y = CAMERA["res"]
    scene.render.filepath = str(out / f"blender_{variant}.png")
    bpy.ops.render.render(write_still=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out / f"scout6m_{variant}.blend"))


if __name__ == "__main__":
    main()
