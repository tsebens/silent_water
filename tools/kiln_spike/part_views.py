"""Clay close-ups of chosen objects in a GLB. blender -b -P part_views.py -- <glb> <out stem> <label> <name,name,...> [context names]"""
import math, sys
import bpy
from mathutils import Vector
a = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=a[0])
sc = bpy.context.scene
want = a[3].split(","); ctx = a[4].split(",") if len(a) > 4 else []
clay = bpy.data.materials.new("clay"); clay.use_nodes = True
clay.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.55, 0.56, 0.58, 1)
clay.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.7
dark = bpy.data.materials.new("dark"); dark.use_nodes = True
dark.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.12, 0.12, 0.13, 1)
pts = []
import re
match = lambda ob, names: any(re.fullmatch(n, ob.name.replace('Mesh_', '')) for n in names)
for ob in sc.objects:
    if ob.type != "MESH":
        ob.hide_render = True; continue
    if match(ob, want):
        ob.data.materials.clear(); ob.data.materials.append(clay)
        for m in ob.modifiers: ob.modifiers.remove(m)
        pts += [ob.matrix_world @ Vector(c) for c in ob.bound_box]
    elif match(ob, ctx):
        ob.data.materials.clear(); ob.data.materials.append(dark)
    else:
        ob.hide_render = True
lo = Vector([min(p[i] for p in pts) for i in range(3)]); hi = Vector([max(p[i] for p in pts) for i in range(3)])
c = (lo + hi) / 2; size = max(hi - lo) * 1.25
cd = bpy.data.cameras.new("C"); cd.type = "ORTHO"; cd.ortho_scale = size
cam = bpy.data.objects.new("C", cd); sc.collection.objects.link(cam); sc.camera = cam
for name, rot, en in (("Key", (0.5, 0.6, -0.7), 3.0), ("Fill", (-0.6, -0.5, -0.3), 1.0), ("Rim", (0.2, -0.8, 0.4), 0.6)):
    ld = bpy.data.lights.new(name, "SUN"); ld.energy = en; ld.angle = 0.3
    lo_ = bpy.data.objects.new(name, ld); sc.collection.objects.link(lo_)
    lo_.rotation_euler = Vector(rot).to_track_quat("-Z", "Y").to_euler()
w = bpy.data.worlds.new("W"); w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.3, 0.31, 0.33, 1); sc.world = w
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 24
sc.render.resolution_x = sc.render.resolution_y = 420
# Blender frame after glTF import: -Y is the model's forward (+Z in glTF), +Z up
for name, d in (("front", (0, -1, 0)), ("side", (1, 0, 0)), ("top", (0, -0.001, 1)), ("back", (0, 1, 0)), ("q34", (0.7, -0.7, 0.45))):
    v = Vector(d).normalized()
    cam.location = c + v * 5
    cam.rotation_euler = (-v).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = f"{a[1]}_{a[2]}_{name}.png"
    bpy.ops.render.render(write_still=True)
