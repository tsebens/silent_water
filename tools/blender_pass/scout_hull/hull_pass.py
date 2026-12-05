"""Inline Blender pass over the cadkit scout shell (#2260). Run by hand; not part of `cadkit build`.

Run:  blender -b --factory-startup -P hull_pass.py -- <base_dir> <models_root> <out_dir> [norender]

<base_dir> is export_base.py's output: the cadkit shell's smooth body with its seats cut (body.stl), the orange bands
(bands.stl), each named seam's cutter (cutters/*.stl) and the fastener well points (layout.json), all in the program's frame
in mm. Blender does what cadkit struggles with: the body becomes a skin of separate panels (hollowed by Solidify, slit through
by the seam cutters, separated), with hardened bevelled edges that catch highlights; the wells are recessed round pockets;
everything gets UVs and tangents. Components are cadkit's own GLBs, placed by the exterior scene's transforms.
Program frame: Y up, bow -Z. Blender: Z up. C maps program to Blender: (x, y, z) -> (x, -z, y).
"""
import json
import math
import re
import sys
import time
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

A = sys.argv[sys.argv.index("--") + 1:]
BASE, MODELS, OUT = Path(A[0]), Path(A[1]), Path(A[2])
RENDER = "norender" not in A
OUT.mkdir(parents=True, exist_ok=True)
T0 = time.time()
THICK = 0.035          # the panel skin's thickness
BEVEL = 0.006          # the panel edge's bevel: the highlight
C = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))

for o in list(bpy.data.objects):
    bpy.data.objects.remove(o)


def mat(name, rgb, rough, metal=0.0, emit=None, glass=False):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1.0)
        b.inputs["Emission Strength"].default_value = 25.0
    if glass:
        b.inputs["Transmission Weight"].default_value = 1.0
        b.inputs["Roughness"].default_value = 0.02
        b.inputs["IOR"].default_value = 1.49
    return m


def srgb(h):
    c = [int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    return tuple(((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in c)


# render-style stand-ins for the palette roles (satin hull, docs/render_style.md); Godot uses the real role .tres files
M = {"hull_metal": mat("hull_metal", srgb("#8E9398"), 0.32, 0.35),
     "control_interface": mat("control_interface", srgb("#E4602C"), 0.38, 0.1),
     "trim_black": mat("trim_black", srgb("#16171A"), 0.45, 0.2),
     "glass": mat("glass", (0.85, 0.95, 1.0), 0.02, glass=True)}
M_LAMP = mat("lamp", (1, 1, 1), 0.3, emit=(0.85, 0.95, 1.0))


def only(*obs):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]


def apply_mods(o):
    only(o)
    for m in list(o.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def stl(path: Path, name: str):
    bpy.ops.wm.stl_import(filepath=str(path), global_scale=0.001, forward_axis="Y", up_axis="Z")
    o = bpy.context.selected_objects[0]
    o.name = name
    o.data.transform(C)           # program frame -> Blender
    only(o)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=1e-5)
    bpy.ops.object.mode_set(mode="OBJECT")
    return o


def smooth(o, angle_deg=35.0):
    """Smooth shading with sharp creases kept (Blender 4.1+: per-face smooth plus sharp edges by angle)."""
    only(o)
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(angle_deg), keep_sharp_edges=False)


# ---------------------------------------------------------------- the skin: hollow the body, slit it at the seams
body = stl(BASE / "body.stl", "Body")
so = body.modifiers.new("skin", "SOLIDIFY")
so.thickness = THICK
so.offset = -1.0                  # inward: the outer surface stays the program's
so.use_even_offset = True
so.use_quality_normals = True
apply_mods(body)
cutters = []
for f in sorted((BASE / "cutters").glob("*.stl")):
    c = stl(f, "cut_" + f.stem)
    c.hide_render = True
    cutters.append(c)
for c in cutters:
    b = body.modifiers.new(c.name, "BOOLEAN")
    b.object = c
    b.operation = "DIFFERENCE"
    b.solver = "EXACT"
    apply_mods(body)
for c in cutters:
    bpy.data.objects.remove(c)
only(body)
bpy.ops.mesh.separate(type="LOOSE")
panels = [o for o in bpy.context.scene.objects if o.name.startswith("Body")]
panels = [o for o in panels if sum(p.area for p in o.data.polygons) > 0.02 or bpy.data.objects.remove(o)]

# ---------------------------------------------------------------- wells: recessed round pockets at cadkit's points
lay = json.load(open(BASE / "layout.json"))
pl = lay["plates"]
wd, wdep = pl["well_diameter_m"], pl["well_depth_m"]
wells = []
for run in lay["runs"].values():
    for w in run:
        p = C @ Vector([c / 1000.0 for c in w["p"]])
        n = (C.to_3x3() @ Vector(w["n"])).normalized()
        bpy.ops.mesh.primitive_cylinder_add(vertices=20, radius=wd / 2, depth=2 * wdep, location=p)
        cy = bpy.context.active_object
        cy.rotation_euler = n.to_track_quat("Z", "Y").to_euler()
        wells.append(cy)
centres = [w.location.copy() for w in wells]
only(*wells)
bpy.ops.object.join()
well_cut = bpy.context.active_object
well_cut.hide_render = True
n_wells = len(wells)
for o in panels:
    lo = Vector(o.bound_box[0]); hi = Vector(o.bound_box[6])
    if any(lo.x - 0.05 <= v.x <= hi.x + 0.05 and lo.y - 0.05 <= v.y <= hi.y + 0.05 and lo.z - 0.05 <= v.z <= hi.z + 0.05
           for v in centres):
        b = o.modifiers.new("wells", "BOOLEAN")
        b.object = well_cut
        b.operation = "DIFFERENCE"
        b.solver = "EXACT"
        apply_mods(o)
bpy.data.objects.remove(well_cut)

# ---------------------------------------------------------------- finish the panels and bands: hardened bevels
for i, o in enumerate(panels):
    o.name = f"Panel_{i:02d}"
    o.data.materials.clear()
    o.data.materials.append(M["hull_metal"])
bands = stl(BASE / "bands.stl", "Bands")
bands.data.materials.append(M["control_interface"])
for o in panels + [bands]:
    smooth(o, 35.0)
    bv = o.modifiers.new("edge", "BEVEL")
    bv.width = BEVEL if o is not bands else 0.003
    bv.segments = 2
    bv.limit_method = "ANGLE"
    bv.angle_limit = math.radians(35)
    bv.harden_normals = True
    bv.miter_outer = "MITER_ARC"
    apply_mods(o)

# ---------------------------------------------------------------- components: cadkit's GLBs at the exterior's transforms
TX = re.compile(r"Transform3D\(([^)]*)\)")


def tscn(path: Path):
    """(ext resource paths by id, [(node name, resource id or None, 4x4 Godot transform)])."""
    txt = path.read_text()
    ext = {m.group(2): m.group(1) for m in re.finditer(r'\[ext_resource [^\]]*path="([^"]+)" id="([^"]+)"\]', txt)}
    nodes = []
    for blk in re.split(r"\n(?=\[node )", txt):
        m = re.match(r'\[node name="([^"]+)"[^\]]*?(?:instance=ExtResource\("([^"]+)"\))?\]', blk)
        if not m:
            continue
        t = TX.search(blk)
        mx = Matrix.Identity(4)
        if t:
            v = [float(x) for x in t.group(1).split(",")]
            mx = Matrix(((v[0], v[3], v[6], v[9]), (v[1], v[4], v[7], v[10]), (v[2], v[5], v[8], v[11]), (0, 0, 0, 1)))
        nodes.append((m.group(1), m.group(2), mx))
    return ext, nodes


def res_path(res: str) -> Path:
    return MODELS / res.split("assets/models/", 1)[1]


def glbs_of(res: str, mx: Matrix):
    """Every GLB a resource instances, with its Godot transform (a .tscn is opened one level)."""
    p = res_path(res)
    if p.suffix == ".glb":
        return [(p, mx)]
    ext, nodes = tscn(p)
    out = []
    for _, rid, m in nodes:
        if rid and ext[rid].endswith(".glb"):
            out.append((res_path(ext[rid]), mx @ m))
    return out


ext, nodes = tscn(MODELS / "vehicles/scout_exterior/scout_exterior.tscn") if "nocomp" not in A else ({}, [])
comp_objs = []
for name, rid, mx in nodes:
    if not rid or name == "Hull":
        continue
    for glb, m in glbs_of(ext[rid], mx):
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=str(glb))
        new = [o for o in bpy.data.objects if o not in before]
        tops = [o for o in new if o.parent is None]
        for o in tops:
            o.matrix_world = (C @ m @ C.inverted()) @ o.matrix_world
        for o in new:
            if o.type != "MESH":
                continue
            for i, s in enumerate(o.data.materials):      # the GLB's materials are named by role
                role = s.name.split(".")[0] if s else ""
                if role in M:
                    o.data.materials[i] = M[role]
                elif role.startswith("lamp") or role.startswith("indicator"):
                    o.data.materials[i] = M_LAMP
            comp_objs.append(o)

# ---------------------------------------------------------------- uv, stats, export (the hull only: panels and bands)
hull_objs = panels + [bands]
for o in hull_objs:
    o.modifiers.new("tri", "TRIANGULATE")
    apply_mods(o)
    only(o)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.003)
    bpy.ops.object.mode_set(mode="OBJECT")
tris = sum(len(o.data.polygons) for o in hull_objs)
build_s = time.time() - T0
only(*hull_objs)
bpy.ops.export_scene.gltf(filepath=str(OUT / "scout_hull_pass.glb"), export_format="GLB", use_selection=True, export_tangents=True)
print(f"PASS stats: panels={len(panels)} wells={n_wells} hull_triangles={tris} components={len(comp_objs)} build_s={build_s:.1f}")
if not RENDER:
    sys.exit(0)

# ---------------------------------------------------------------- render (render_style: dim, rim key, teal haze)
scn = bpy.context.scene
scn.render.engine = "CYCLES"
scn.cycles.samples = 96
scn.cycles.use_denoising = True
scn.render.resolution_x, scn.render.resolution_y = 1280, 720
scn.view_settings.view_transform = "AgX"
w = bpy.data.worlds.new("w")
scn.world = w
w.use_nodes = True
w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.004, 0.022, 0.03, 1)
w.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.6


def area(name, loc, energy, size, rgb):
    li = bpy.data.lights.new(name, "AREA")
    li.energy, li.size, li.color = energy, size, rgb
    o = bpy.data.objects.new(name, li)
    o.location = loc
    scn.collection.objects.link(o)
    o.rotation_euler = (Vector((0, 0, 0)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()


area("Key", (-4, 6, 9), 2600, 4, (0.75, 0.9, 1.0))
area("Rim", (5, -7, 3), 1400, 3, (0.6, 0.85, 1.0))
area("Warm", (6, 5, -3), 500, 3, (1.0, 0.7, 0.4))
area("Fill", (8, 2, 2), 120, 6, (0.4, 0.6, 0.7))


def shot(name, loc, target=(0, 0, 0.2), lens=50, dof=None, ortho=None):
    cam = bpy.data.cameras.new(name)
    cam.lens = lens
    if ortho:
        cam.type = "ORTHO"
        cam.ortho_scale = ortho
    if dof:
        cam.dof.use_dof = True
        cam.dof.focus_distance, cam.dof.aperture_fstop = dof
    o = bpy.data.objects.new(name, cam)
    scn.collection.objects.link(o)
    o.location = loc
    o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    scn.camera = o
    scn.render.filepath = str(OUT / f"render_{name}.png")
    bpy.ops.render.render(write_still=True)


# bow is +Y in Blender. The base art: three-quarter from the front, starboard side (+X), above.
shot("concept_view", (11.5, 8.5, 6.0), target=(0, 0.3, 0.2), lens=45)
shot("side", (20, 0, 0.2), target=(0, 0, 0.2), ortho=10.5)
shot("rear_left_high", (-9.5, -9.0, 8.0), lens=45)
shot("close", (5.8, 3.6, 3.6), target=(1.2, 1.0, 1.3), lens=55, dof=(5.2, 2.8))
print(f"PASS done in {time.time() - T0:.1f}s")
