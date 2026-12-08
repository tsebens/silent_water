"""Render a GLB from a few orbit views in Blender (Cycles). blender -b -P blender_glb.py -- <in.glb> <out stem>"""
import math, sys
import bpy
from mathutils import Vector
a = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=a[0])
sc = bpy.context.scene
for ob in sc.objects:
    if ob.type == "MESH":
        for p in ob.data.polygons: p.use_smooth = True
cd = bpy.data.cameras.new("C"); cd.lens = 70
cam = bpy.data.objects.new("C", cd); sc.collection.objects.link(cam); sc.camera = cam
for name, rot, en in (("Key", (0.5, -0.6, -0.7), 3.0), ("Fill", (-0.6, 0.5, -0.3), 0.8)):
    ld = bpy.data.lights.new(name, "SUN"); ld.energy = en; ld.angle = 0.2
    lo = bpy.data.objects.new(name, ld); sc.collection.objects.link(lo)
    lo.rotation_euler = Vector(rot).to_track_quat("-Z", "Y").to_euler()
w = bpy.data.worlds.new("W"); w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.35, 0.36, 0.38, 1); sc.world = w
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 48
sc.render.resolution_x, sc.render.resolution_y = 700, 1000
# glTF +Y up -> Blender +Z up; kiln forward +X stays +X
for name, az in (("front34", 35), ("back34", 215), ("front", 0)):
    r = math.radians(az); t = Vector((0, 0, 1.03)); d = 7.5
    cam.location = t + d * Vector((math.cos(r), math.sin(r) * -1, 0.12))
    cam.rotation_euler = (t - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = f"{a[1]}_{name}.png"
    bpy.ops.render.render(write_still=True)
