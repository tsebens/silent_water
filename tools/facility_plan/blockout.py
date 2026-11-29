"""Greybox a facility from its plan's layout.json, in headless Blender, and render fixed cameras.

    blender -b --factory-startup --python-exit-code 1 -P tools/facility_plan/blockout.py -- \
        <layout.json> <out_dir> [camera ids]

Builds the ledge and the chasm, an exterior mass per structure, the tunnels, the rooms (floors, walls with door
openings, a marker per objective), the docking arm's struts and the sub at the collar for scale. Renders each camera
in CAMERAS with Workbench to <out_dir>/<id>.jpg and saves <out_dir>/blockout.blend. Groups let a camera hide parts:
exterior, interior, terrain, tunnels, sub.

Site frame (as in the plan): x along the ledge, z inland (the chasm at z < 0), y up. Blender: X = x, Y = z, Z = y.
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1:]
LAYOUT = Path(ARGS[0])
OUT = Path(ARGS[1])
ONLY = set(ARGS[2:])

COL = {
    "terrain": (0.20, 0.23, 0.22), "cliff": (0.13, 0.15, 0.15), "concrete": (0.55, 0.56, 0.55),
    "concrete_dark": (0.40, 0.41, 0.41), "floor": (0.30, 0.32, 0.34), "wall_work": (0.42, 0.52, 0.62),
    "wall_live": (0.66, 0.56, 0.44), "wall_keep": (0.66, 0.38, 0.34), "wall_corridor": (0.50, 0.51, 0.53),
    "objective": (0.95, 0.78, 0.20), "sub": (0.85, 0.48, 0.12), "strut": (0.36, 0.37, 0.38),
    "neon_amber": (1.0, 0.62, 0.20), "window": (1.0, 0.82, 0.52), "frame": (0.16, 0.17, 0.18),
    "beacon": (0.90, 0.15, 0.10), "cable": (0.12, 0.12, 0.13), "tank": (0.62, 0.56, 0.44),
    "lamp_dead": (0.40, 0.07, 0.05), "drone": (0.78, 0.70, 0.32), "module_face": (0.62, 0.64, 0.66),
    "handle": (0.90, 0.45, 0.12), "screen": (0.20, 0.75, 0.72), "diver": (0.80, 0.55, 0.25),
}
KEEP_ALIVE = {"life_support", "reactor_control", "reactor_hall", "switchgear", "refuge", "lockout", "dock_airlock",
              "workshop", "dive_locker", "spares", "maint_hall", "dock_passage"}
LIVING_LEVELS = {"L2"}

CAMERAS = [
    # id, position, target (site frame), lens mm, hidden groups
    {"id": "chasm_approach", "pos": (-4, -4, -48), "look": (22, 3, 10), "lens": 24, "hide": []},
    {"id": "edge_profile", "pos": (-55, 6, -14), "look": (20, 2, 8), "lens": 28, "hide": []},
    {"id": "overview", "pos": (-45, 55, -70), "look": (18, 0, 22), "lens": 30, "hide": []},
    {"id": "cutaway", "pos": (-38, 42, -40), "look": (8, 0, 12), "lens": 30, "hide": ["exterior", "tunnel_shell"]},
    {"id": "dock_from_below", "pos": (44, -16, -14), "look": (34, -2, -4), "lens": 22, "hide": []},
]


def mat(name: str) -> bpy.types.Material:
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
        c = COL[name]
        m.diffuse_color = (*c, 1.0)
    return m


def B(x: float, y: float, z: float) -> Vector:
    return Vector((x, z, y))


def obj_from(name: str, bm: bmesh.types.BMesh, material: str, group: str) -> bpy.types.Object:
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat(material))
    o = bpy.data.objects.new(name, me)
    o["group"] = group
    bpy.context.scene.collection.objects.link(o)
    return o


def box(name: str, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, material: str, group: str) -> bpy.types.Object:
    bm = bmesh.new()
    vs = [bm.verts.new(B(x, y, z)) for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)]
    idx = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    for f in idx:
        bm.faces.new([vs[i] for i in f])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return obj_from(name, bm, material, group)


def strut(name: str, a: tuple[float, float, float], b: tuple[float, float, float], w: float, material: str, group: str) -> None:
    """A square beam from a to b (site frame)."""
    va, vb = B(*a), B(*b)
    d = vb - va
    o = box(name, -w / 2, w / 2, -w / 2, w / 2, 0, d.length, material, group)  # along site z = Blender Y
    o.matrix_world = (Vector((0, 1, 0)).rotation_difference(d.normalized())).to_matrix().to_4x4()
    o.location = va


def gaps_on_edge(doors: list[dict], level: str, fixed: str, value: float, lo: float, hi: float) -> list[tuple[float, float]]:
    """Door openings on one wall: intervals along the wall."""
    out = []
    for d in doors:
        if d.get("level") not in (None, level) or d["kind"] == "hatch":
            continue
        x, z = d["at"]
        along, across = (x, z) if fixed == "z" else (z, x)
        if abs(across - value) <= 0.05 and lo - 0.05 <= along <= hi + 0.05:
            out.append((along - d["width"] / 2, along + d["width"] / 2))
    return sorted(out)


def walls(room: dict, level: str, floor_y: float, height: float, doors: list[dict], material: str) -> None:
    x0, x1, z0, z1 = room["rect"]
    t = 0.12
    mine = [d for d in doors if room["id"] in d["between"]]
    for fixed, value, lo, hi in (("z", z0, x0, x1), ("z", z1, x0, x1), ("x", x0, z0, z1), ("x", x1, z0, z1)):
        cuts = gaps_on_edge(mine, level, fixed, value, lo, hi)
        segs, cur = [], lo
        for a, b in cuts:
            if a > cur:
                segs.append((cur, a))
            cur = max(cur, b)
        if cur < hi:
            segs.append((cur, hi))
        inset = t if value in (z0, x0) else -t
        for k, (a, b) in enumerate(segs):
            if b - a < 0.05:
                continue
            name = f"{room['id']}_{level}_wall_{fixed}{value:g}_{k}"
            if fixed == "z":
                box(name, a, b, floor_y, floor_y + height, min(value, value + inset), max(value, value + inset), material, "interior")
            else:
                box(name, min(value, value + inset), max(value, value + inset), floor_y, floor_y + height, a, b, material, "interior")


FACES = {  # outward direction and the direction along the face, in the site frame (x, y, z)
    "south": ((0, 0, -1), (1, 0, 0)), "north": ((0, 0, 1), (1, 0, 0)),
    "west": ((-1, 0, 0), (0, 0, 1)), "east": ((1, 0, 0), (0, 0, 1)),
}


def extrude(name: str, origin: tuple[float, float, float], out: tuple[float, float, float], along: tuple[float, float, float],
            pts: list[tuple[float, float]], thick: float, material: str, group: str) -> None:
    """A slab whose outline is `pts` (u outward, v up) in the plane of `out` and up, `thick` wide along `along`."""
    bm = bmesh.new()
    rings = []
    for t in (-thick / 2, thick / 2):
        ring = []
        for u, v in pts:
            x = origin[0] + out[0] * u + along[0] * t
            y = origin[1] + v
            z = origin[2] + out[2] * u + along[2] * t
            ring.append(bm.verts.new(B(x, y, z)))
        rings.append(ring)
    n = len(pts)
    bm.faces.new(rings[0])
    bm.faces.new(rings[1][::-1])
    for k in range(n):
        bm.faces.new((rings[0][k], rings[0][(k + 1) % n], rings[1][(k + 1) % n], rings[1][k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    obj_from(name, bm, material, group)


def exterior(s: dict) -> None:
    ex = s.get("exterior", {})
    sid = s["id"]
    x0, x1, z0, z1 = s["rect"]
    w = ex.get("wall_m", 0.6)
    lo = min(l["floor_y"] for l in s["levels"]) - 0.6
    hi = max(l["floor_y"] + l["height"] for l in s["levels"]) + 0.8
    X0, X1, Z0, Z1 = x0 - w, x1 + w, z0 - w, z1 + w
    box(f"{sid}_mass", X0, X1, lo, hi, Z0, Z1, "concrete", "exterior")
    top = hi
    pl = ex.get("plinth")
    if pl:
        o = pl["out_m"]
        box(f"{sid}_plinth", X0 - o, X1 + o, -0.6, pl["height_m"], Z0 - o, Z1 + o, "concrete_dark", "exterior")
    tier = ex.get("tier")
    if tier:
        tz0 = Z0 - tier["chasm_m"]
        tx0, tx1 = X0 - tier["sides_m"], X1 + tier["sides_m"]
        box(f"{sid}_tier", tx0, tx1, hi, hi + tier["height_m"], tz0, Z1, "concrete", "exterior")
        top = hi + tier["height_m"]
        k, x = 0, tx0 + tier["rib_spacing_m"] / 2
        while x < tx1:  # ribs under the overhang toward the chasm
            box(f"{sid}_rib_{k}", x - 0.3, x + 0.3, hi - tier["rib_depth_m"], hi, tz0, Z0, "concrete_dark", "exterior")
            x += tier["rib_spacing_m"]
            k += 1
        st = ex.get("struts")
        if st:
            base_y = pl["height_m"] if pl else 0.0
            base_z = Z0 - (pl["out_m"] if pl else 0.0)
            k, x = 0, tx0 + st["spacing_m"] / 2
            while x < tx1:
                strut(f"{sid}_strut_{k}", (x, base_y, base_z), (x, hi - tier["rib_depth_m"], tz0 + 0.8), st["width_m"], "concrete", "exterior")
                x += st["spacing_m"]
                k += 1
    fins = ex.get("fins")
    if fins:
        for face in fins["faces"]:
            out, along = FACES[face]
            fixed = {"south": Z0, "north": Z1, "west": X0, "east": X1}[face]
            lo_a, hi_a = (X0, X1) if face in ("south", "north") else (Z0, Z1)
            h = (top if not tier or face != "north" else hi) - 0.0
            d = fins["depth_m"]
            k, a = 0, lo_a + fins["spacing_m"] / 2
            while a < hi_a:
                origin = (a, 0.0, fixed) if face in ("south", "north") else (fixed, 0.0, a)
                extrude(f"{sid}_fin_{face}_{k}", origin, out, along, [(0, -0.5), (d, -0.5), (d, h * 0.3), (0, h)],
                        fins["thick_m"], "concrete", "exterior")
                a += fins["spacing_m"]
                k += 1
    for key, mat_name in (("mast", "strut"), ("stack", "concrete_dark")):
        m = ex.get(key)
        if m:
            mx, mz = m["at"]
            hw = m["width_m"] / 2
            box(f"{sid}_{key}", mx - hw, mx + hw, top, top + m["height_m"], mz - hw, mz + hw, mat_name, "exterior")
    win = ex.get("windows")
    if win:  # lit slots in a dark frame, standing just proud of the face
        for face in win["faces"]:
            fixed = {"south": Z0, "north": Z1, "west": X0, "east": X1}[face]
            out = 1 if face in ("north", "east") else -1
            lo_a, hi_a = (X0, X1) if face in ("south", "north") else (Z0, Z1)
            for row in win["rows"]:
                k, a = 0, lo_a + win["spacing_m"] / 2
                while a + win["length_m"] / 2 < hi_a:
                    a0, a1 = a - win["length_m"] / 2, a + win["length_m"] / 2
                    y0, y1 = row["y_m"], row["y_m"] + row["h_m"]
                    for kind, grow, proud, m in (("frame", 0.12, 0.06, "frame"), ("glass", 0.0, 0.10, "window")):
                        c0, c1 = sorted((fixed, fixed + out * proud))
                        if face in ("south", "north"):
                            box(f"{sid}_win_{face}_{y0:g}_{k}_{kind}", a0 - grow, a1 + grow, y0 - grow, y1 + grow, c0, c1, m, "exterior")
                        else:
                            box(f"{sid}_win_{face}_{y0:g}_{k}_{kind}", c0, c1, y0 - grow, y1 + grow, a0 - grow, a1 + grow, m, "exterior")
                    a += win["spacing_m"]
                    k += 1
    tw = ex.get("tier_windows")
    if tw and tier:
        tz0 = Z0 - tier["chasm_m"]
        tx0, tx1 = X0 - tier["sides_m"], X1 + tier["sides_m"]
        y0 = hi + tier["height_m"] * 0.22
        k, a = 0, tx0 + tw["spacing_m"] / 2
        while a + tw["length_m"] / 2 < tx1:
            box(f"{sid}_tierwin_{k}_frame", a - tw["length_m"] / 2 - 0.12, a + tw["length_m"] / 2 + 0.12, y0 - 0.12, y0 + tw["h_m"] + 0.12, tz0 - 0.06, tz0, "frame", "exterior")
            box(f"{sid}_tierwin_{k}", a - tw["length_m"] / 2, a + tw["length_m"] / 2, y0, y0 + tw["h_m"], tz0 - 0.10, tz0, "window", "exterior")
            a += tw["spacing_m"]
            k += 1
    keel = ex.get("keel_m")
    if keel:
        for k, x in enumerate((X0 + 1.0, X1 - 1.0)):
            box(f"{sid}_keel_{k}", x - 0.6, x + 0.6, lo - keel, lo, Z0, Z1, "concrete_dark", "exterior")
    for n in ex.get("neon", []):  # where the amber strips go: thin lines on the edges
        if n == "tier_front" and tier:
            y = hi + tier["height_m"] * 0.55
            box(f"{sid}_neon_tier", X0 - tier["sides_m"], X1 + tier["sides_m"], y - 0.12, y + 0.12,
                Z0 - tier["chasm_m"] - 0.06, Z0 - tier["chasm_m"], "neon_amber", "exterior")
        elif n == "plinth_front" and pl:
            y = pl["height_m"] - 0.3
            box(f"{sid}_neon_plinth", X0 - pl["out_m"], X1 + pl["out_m"], y - 0.1, y + 0.1,
                Z0 - pl["out_m"] - 0.06, Z0 - pl["out_m"], "neon_amber", "exterior")
        elif n == "arm_edges":
            for k, x in enumerate((X0 - 0.06, X1)):
                box(f"{sid}_neon_edge_{k}", x, x + 0.06, hi - 0.6, hi - 0.4, Z0, Z1, "neon_amber", "exterior")


def build(layout: dict) -> None:
    structs = {s["id"]: s for s in layout["structures"]}
    # terrain: the ledge top at y = 0 for z >= 0, a cliff down into the chasm, a far wall across it
    box("ledge_top", -160, 200, -1.0, 0, 0, 220, "terrain", "terrain")
    box("cliff", -160, 200, -160, -1.0, 0, 220, "cliff", "terrain")  # its z = 0 face is the cliff, 160 m of it
    for i, (x, w) in enumerate(((-120, 30), (-60, 22), (90, 26), (150, 30))):  # a ragged lip: a few boulders on the edge
        box(f"lip_{i}", x, x + w, 0, 2.5, 0.0, 4.0, "cliff", "terrain")
    # exterior: per structure, from its `exterior` block (the shell is far bigger than the rooms)
    for s in layout["structures"]:
        exterior(s)
    # docking arm: it overhangs the chasm, so it gets struts back to the cliff face
    if "dock" in structs:
        x0, x1, z0, z1 = structs["dock"]["rect"]
        for x in (x0, x1):
            strut(f"dock_strut_{x:g}", (x, -12, -0.5), (x, -0.6, z0), 1.0, "strut", "exterior")
            strut(f"dock_brace_{x:g}", (x, -12, -0.5), (x, -0.6, (z0 + z1) / 2), 0.8, "strut", "exterior")
    # tunnels: a concrete tube on the seabed
    for t in layout["tunnels"]:
        w, h = t["width"] + 1.0, t["height"] + 1.0
        for k, (p, q) in enumerate(zip(t["path"], t["path"][1:])):
            (ax, az), (bx, bz) = p, q
            box(f"{t['id']}_{k}", min(ax, bx) - (w / 2 if ax == bx else 0), max(ax, bx) + (w / 2 if ax == bx else 0), -0.5, h - 0.5,
                min(az, bz) - (w / 2 if az == bz else 0), max(az, bz) + (w / 2 if az == bz else 0), "concrete_dark", "tunnel_shell")
    # rooms: a floor, walls with openings, objective markers
    for r in layout["rooms"]:
        x0, x1, z0, z1 = r["rect"]
        for lv, fy, ht in zip(r["levels"], r["floor_y"], r["height"]):
            box(f"{r['id']}_{lv}_floor", x0, x1, fy - 0.1, fy, z0, z1, "floor", "interior")
            material = ("wall_corridor" if r["corridor"] else "wall_keep" if r["id"] in KEEP_ALIVE
                        else "wall_live" if lv in LIVING_LEVELS else "wall_work")
            walls(r, lv, fy, ht, layout["doors"], material)
            if any(t.startswith("objective_") for t in r["tags"]):
                cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
                box(f"{r['id']}_{lv}_objective", cx - 0.4, cx + 0.4, fy, fy + 1.6, cz - 0.4, cz + 0.4, "objective", "interior")
    # the sub at the collar, its dorsal hatch to the arm's floor (a 10 m capsule with a tower)
    hatch = next((d for d in layout["doors"] if "sub" in d["between"]), None)
    if hatch:
        hx, hz = hatch["at"]
        dock = next((s for s in layout["structures"] if s.get("exterior", {}).get("collar_m")), None)
        collar = dock["exterior"]["collar_m"] if dock else 0.0
        top = -0.6 - collar  # the arm's underside, then the collar's trunk
        if collar:
            bm = bmesh.new()
            bmesh.ops.create_cone(bm, cap_ends=True, segments=16, radius1=1.0, radius2=1.0, depth=collar)
            bmesh.ops.translate(bm, vec=B(hx, -0.6 - collar / 2, hz), verts=bm.verts)
            obj_from("collar_trunk", bm, "concrete_dark", "exterior")
            bm = bmesh.new()
            bmesh.ops.create_cone(bm, cap_ends=True, segments=24, radius1=1.6, radius2=1.6, depth=0.15)
            bmesh.ops.translate(bm, vec=B(hx, -0.68, hz), verts=bm.verts)
            obj_from("collar_ring", bm, "neon_amber", "exterior")
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=12, radius=1.0)
        bmesh.ops.scale(bm, vec=Vector((5.0, 1.9, 1.5)), verts=bm.verts)  # x along the ledge, 10 m long
        bmesh.ops.translate(bm, vec=B(hx, top - 1.5 - 1.5, hz), verts=bm.verts)
        obj_from("sub_hull", bm, "sub", "sub")
        box("sub_tower", hx - 0.6, hx + 0.6, top - 1.5, top, hz - 0.6, hz + 0.6, "sub", "sub")


def setup() -> None:
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_WORKBENCH"
    scn.render.resolution_x, scn.render.resolution_y = 1600, 900
    sh = scn.display.shading
    sh.light = "STUDIO"
    sh.color_type = "MATERIAL"
    sh.show_cavity = True
    sh.cavity_type = "BOTH"
    sh.show_shadows = True
    sh.shadow_intensity = 0.4
    sh.show_object_outline = True
    sh.object_outline_color = (0.05, 0.06, 0.07)
    scn.display.render_aa = "8"
    w = bpy.data.worlds.new("w")
    w.color = (0.02, 0.07, 0.09)
    scn.world = w
    scn.view_settings.view_transform = "Standard"
    scn.render.image_settings.file_format = "JPEG"
    scn.render.image_settings.quality = 88


def render(cam: dict) -> Path:
    scn = bpy.context.scene
    c = bpy.data.objects.get("cam") or bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    if c.name not in scn.collection.objects:
        scn.collection.objects.link(c)
    scn.camera = c
    c.data.clip_end = 2000
    pos, look = B(*cam["pos"]), B(*cam["look"])
    c.location = pos
    d = look - pos
    if abs(d.normalized().z) > 0.99:
        c.rotation_euler = (0.0, 0.0, 0.0)
    else:
        c.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    if "ortho" in cam:
        c.data.type = "ORTHO"
        c.data.ortho_scale = cam["ortho"]
    else:
        c.data.type = "PERSP"
        c.data.lens = cam.get("lens", 28)
    hide = set(cam.get("hide", []))
    for o in scn.objects:
        if o.type == "MESH":
            o.hide_render = o.get("group", "") in hide
    out = OUT / f"{cam['id']}.jpg"
    scn.render.filepath = str(out)
    bpy.ops.render.render(write_still=True)
    return out


def cylinder(name: str, x: float, z: float, r: float, y0: float, y1: float, material: str, group: str, segments: int = 12) -> None:
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=r, radius2=r, depth=y1 - y0)
    bmesh.ops.translate(bm, vec=B(x, (y0 + y1) / 2, z), verts=bm.verts)
    obj_from(name, bm, material, group)


def module(e: dict) -> None:
    """A science module at a cylinder footprint's centre: `yaw` (degrees, 0 faces -z, 90 faces +x) and `pitch`
    (degrees the face tilts up; 90 faces straight up). The face plate is 0.34 x 0.28 m and stands 0.1 m proud."""
    from mathutils import Matrix
    (cx, cz) = e["cylinder"]["at"]
    yc = float(e.get("base_y", 0.0)) + 0.14
    parts = [("plate", -0.17, 0.17, -0.14, 0.14, 0.0, 0.1, "module_face"),
             ("screen", -0.1, 0.1, -0.02, 0.1, 0.1, 0.112, "screen"),
             ("handle_l", -0.215, -0.185, -0.11, 0.11, 0.02, 0.15, "handle"),
             ("handle_r", 0.185, 0.215, -0.11, 0.11, 0.02, 0.15, "handle")]
    rot = Matrix.Rotation(math.radians(float(e.get("yaw", 0.0))), 4, "Z") @ Matrix.Rotation(math.radians(-float(e.get("pitch", 0.0))), 4, "X")
    for name, x0, x1, ya, yb, d0, d1, mt in parts:
        o = box(f"{e['id']}_{name}", x0, x1, ya, yb, -d1, -d0, mt, "exterior")  # local: the face points toward -z
        o.matrix_world = Matrix.Translation(B(cx, yc, cz)) @ rot
    return None


def build_site(layout: dict) -> None:
    """An exterior site (`cadkit site`'s layout): the seabed, its elements, cables, the hovering sub."""
    box("seabed", -200, 200, -2.0, 0.0, -200, 200, "terrain", "terrain")
    mats = {"node": "concrete", "plinth": "concrete_dark", "post": "concrete", "mast": "strut", "beacon": "beacon",
            "light": "neon_amber", "cable_bay": "concrete_dark", "fin": "concrete", "lamp_ring": "neon_amber",
            "emitter": "frame", "tank": "tank", "gantry": "strut", "chamber": "concrete",
            "cradle": "strut", "drone": "drone", "pinger": "beacon", "intake": "strut"}
    for e in layout["elements"]:
        y0 = float(e.get("base_y", 0.0))
        y1 = y0 + float(e["height"])
        m = mats.get(e.get("role", ""), "concrete")
        if e.get("role") == "module":  # a science module (the sub's chassis, #529): face plate, orange handles, screen
            module(e)
            continue
        if e.get("role") == "diver":  # a 1.8 m figure for scale
            (cx, cz), r = e["cylinder"]["at"], e["cylinder"]["radius"]
            cylinder(e["id"], cx, cz, r, y0, y1 - 0.3, "diver", "exterior", 10)
            bm = bmesh.new()
            bmesh.ops.create_uvsphere(bm, u_segments=10, v_segments=6, radius=0.15)
            bmesh.ops.translate(bm, vec=B(cx, y1 - 0.15, cz), verts=bm.verts)
            obj_from(f"{e['id']}_head", bm, "diver", "exterior")
            continue
        if "box" in e and "gable_eave" in e:  # a box with a gabled top: ridge along x at mid z
            x0, x1, z0, z1 = e["box"]
            ye, zm = y0 + float(e["gable_eave"]), (z0 + z1) / 2
            bm = bmesh.new()
            pts = [(z0, y0), (z1, y0), (z1, ye), (zm, y1), (z0, ye)]
            a = [bm.verts.new(B(x0, y, z)) for z, y in pts]
            b = [bm.verts.new(B(x1, y, z)) for z, y in pts]
            bm.faces.new(a); bm.faces.new(b[::-1])
            for k in range(5):
                bm.faces.new([a[k], a[(k + 1) % 5], b[(k + 1) % 5], b[k]])
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
            obj_from(e["id"], bm, m, "exterior")
            continue
        if "box" in e and e.get("role") == "drone":  # a survey drone: a torpedo-like capsule along its box's long axis
            x0, x1, z0, z1 = e["box"]
            bm = bmesh.new()
            bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=8, radius=1.0)
            bmesh.ops.scale(bm, vec=Vector(((x1 - x0) / 2, (z1 - z0) / 2, (y1 - y0) / 2)), verts=bm.verts)
            bmesh.ops.translate(bm, vec=B((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), verts=bm.verts)
            obj_from(e["id"], bm, m, "exterior")
        elif "box" in e:
            x0, x1, z0, z1 = e["box"]
            box(e["id"], x0, x1, y0, y1, z0, z1, m, "exterior")
        else:
            (cx, cz), r = e["cylinder"]["at"], e["cylinder"]["radius"]
            if e.get("role") == "lamp_ring":  # separate lamps on a slim collar, never a solid glowing band
                cylinder(e["id"], cx, cz, r * 0.92, y0, y1, "concrete_dark", "exterior", 16)
                for k in range(16):
                    a = 2 * math.pi * k / 16
                    cylinder(f"{e['id']}_lamp_{k}", cx + r * math.cos(a), cz + r * math.sin(a), 0.11, y0 + 0.1, y1 - 0.1, "neon_amber", "exterior", 6)
                continue
            if e.get("role") == "marker":  # a route marker: a short concrete post, a lamp on top (amber live, dim red dead)
                cylinder(e["id"], cx, cz, r, y0, y1 - 0.25, "concrete_dark", "exterior", 6)
                lamp = "neon_amber" if "live" in e.get("tags", []) else "lamp_dead"
                cylinder(f"{e['id']}_lamp", cx, cz, r * 0.8, y1 - 0.25, y1, lamp, "exterior", 6)
                continue
            if e.get("role") == "light":  # a dark post with a lit head
                cylinder(e["id"], cx, cz, r, y0, y1 - 0.3, "strut", "exterior", 8)
                cylinder(f"{e['id']}_head", cx, cz, r * 1.6, y1 - 0.3, y1, "neon_amber", "exterior", 8)
                continue
            cylinder(e["id"], cx, cz, r, y0, y1, m, "exterior", 8 if e.get("role") == "post" else 12)
            if e.get("role") == "post":  # a ribbed post: a wider foot, the sensor head on top
                cylinder(f"{e['id']}_foot", cx, cz, r * 1.6, y0, y0 + 0.8, "concrete_dark", "exterior", 8)
                cylinder(f"{e['id']}_head", cx, cz, r * 0.7, y1, y1 + 0.9, "frame", "exterior", 8)
    for s in layout.get("service_points", []):  # a housing or hatch frame at each, with a lit bar above it
        x, z = s["at"]
        fx, fz = {"south": (0, -1), "north": (0, 1), "west": (-1, 0), "east": (1, 0)}[s["faces"]]
        w, h = s.get("size", [0.9, 0.7])  # a small site's hatches are smaller
        d = 0.25 if w > 0.5 else 0.08
        cx, cz = x + fx * d / 2, z + fz * d / 2
        hx, hz = (w / 2, d / 2) if fx == 0 else (d / 2, w / 2)
        box(f"{s['id']}_hatch", cx - hx, cx + hx, s["y"] - h / 2, s["y"] + h / 2, cz - hz, cz + hz, "frame", "exterior")
        box(f"{s['id']}_lamp", cx - hx, cx + hx, s["y"] + h / 2 + 0.05, s["y"] + h / 2 + 0.12, cz - hz, cz + hz, "neon_amber", "exterior")
    for cb in layout.get("cables", []):
        pts = cb["path"]
        brk = cb.get("break_at")
        for k, ((ax, az), (bx, bz)) in enumerate(zip(pts, pts[1:])):
            segs = [((ax, az), (bx, bz))]
            if brk:  # leave a gap at the break, the cut ends a little apart
                t = ((brk[0] - ax) * (bx - ax) + (brk[1] - az) * (bz - az)) / max(1e-9, (bx - ax) ** 2 + (bz - az) ** 2)
                if 0 < t < 1 and math.dist(brk, (ax + t * (bx - ax), az + t * (bz - az))) < 0.2:
                    L = math.dist((ax, az), (bx, bz))
                    g = 0.6 / L
                    segs = [((ax, az), (ax + (t - g) * (bx - ax), az + (t - g) * (bz - az))),
                            ((ax + (t + g) * (bx - ax), az + (t + g) * (bz - az)), (bx, bz))]
            for j, (p, q) in enumerate(segs):
                g = float(cb.get("gauge_m", 0.22))
                strut(f"{cb['id']}_{k}_{j}", (p[0], g * 0.55, p[1]), (q[0], g * 0.55, q[1]), g, "cable", "exterior")
    hv = layout["sub_hover"]
    sub = layout["sub"]
    hx, hz = hv["at"]
    keel = hv["keel_y"]
    if hv.get("dock", {}).get("from") == "below":  # a connector on the saddle the sub rests on, lit
        cx, cz = hv["dock"]["port_at"]
        cylinder("connector", cx, cz, 0.45, keel - 0.05, keel + 0.05, "neon_amber", "exterior", 16)
    elif hv.get("dock"):  # the collar: a ring in the arm's underside, lit
        cx, cz = hv["dock"]["collar_at"]
        top = keel + sub["height_m"] + sub["tower_m"]
        cylinder("collar", cx, cz, 1.3, top - 0.25, top, "neon_amber", "exterior", 16)
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=12, radius=1.0)
    sx, sz = (sub["length_m"] / 2, sub["width_m"] / 2) if hv.get("heading", "x") == "x" else (sub["width_m"] / 2, sub["length_m"] / 2)
    bmesh.ops.scale(bm, vec=Vector((sx, sz, sub["height_m"] / 2)), verts=bm.verts)
    bmesh.ops.translate(bm, vec=B(hx, keel + sub["height_m"] / 2, hz), verts=bm.verts)
    obj_from("sub_hull", bm, "sub", "sub")
    box("sub_tower", hx - 0.6, hx + 0.6, keel + sub["height_m"] - 0.2, keel + sub["height_m"] + sub["tower_m"], hz - 0.6, hz + 0.6, "sub", "sub")


def main() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    setup()
    layout = json.loads(LAYOUT.read_text(encoding="utf-8"))
    if layout.get("kind") == "site":
        build_site(layout)
    else:
        build(layout)
    cams = layout.get("cameras") or CAMERAS
    OUT.mkdir(parents=True, exist_ok=True)
    done = [str(render(c)) for c in cams if not ONLY or c["id"] in ONLY]
    bpy.ops.wm.save_as_mainfile(filepath=str(OUT / "blockout.blend"))
    print("BLOCKOUT " + json.dumps(done))


main()
