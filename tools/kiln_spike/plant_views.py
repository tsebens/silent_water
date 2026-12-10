"""Shaded views of the kiln plant GLB from the blockout's cameras. blender -b -P plant_views.py -- <in.glb> <out stem>"""
import math, sys
import bpy
from mathutils import Vector
a = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=a[0])
sc = bpy.context.scene
cd = bpy.data.cameras.new("C"); cd.sensor_width = 36
cam = bpy.data.objects.new("C", cd); sc.collection.objects.link(cam); sc.camera = cam
for name, rot, en in (("Key", (0.35, 0.55, -0.75), 2.2), ("Fill", (-0.6, -0.3, -0.4), 0.5)):
    ld = bpy.data.lights.new(name, "SUN"); ld.energy = en; ld.angle = 0.15
    ld.color = (0.75, 0.88, 0.95)
    lo = bpy.data.objects.new(name, ld); sc.collection.objects.link(lo)
    lo.rotation_euler = Vector(rot).to_track_quat("-Z", "Y").to_euler()
w = bpy.data.worlds.new("W"); w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.02, 0.07, 0.09, 1)
w.node_tree.nodes["Background"].inputs[1].default_value = 1.6
sc.world = w
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 40
sc.render.resolution_x, sc.render.resolution_y = 1366, 768
sc.view_settings.view_transform = "AgX"
# Blender frame here is the blockout's: X = site x, Y = site z, Z = up.
for name, pos, look, lens in (("three_quarter", (-34, -34, 16), (0, 0, 4), 26),
                              ("back", (16, 34, 5), (0, 9, 1.5), 26),
                              ("approach", (14, -55, 6), (0, 0, 4), 28)):
    cd.lens = lens
    cam.location = Vector(pos)
    cam.rotation_euler = (Vector(look) - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = f"{a[1]}_{name}.png"
    bpy.ops.render.render(write_still=True)
