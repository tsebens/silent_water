"""Blender: a picture of which part is which: blender -b --factory-startup -P parts_sheet_bpy.py -- <rigged.glb> <out.png>

Tripo numbers the parts as it likes, so the settings file can only be written after looking. Draws every part in its
own flat colour, front and back, and prints PART <n> <colour> <centre> <size> <triangles> for each (Z up, metres of the
model's own scale)."""
import bpy, sys, math, colorsys
from mathutils import Vector, Matrix
argv = sys.argv[sys.argv.index("--") + 1:]; src, out = argv[0], argv[1]
bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=src, merge_vertices=True)
parts = sorted([o for o in bpy.data.objects if o.type == "MESH" and "tripo_part" in o.name], key=lambda o: int(o.name.split("_")[-1].split(".")[0]))
for o in bpy.data.objects:
    if o.type == "MESH" and o not in parts: o.hide_render = True
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE"); pb = arm.pose.bones; M = arm.matrix_world
fwd = (M @ pb["L_ToeBase"].head) - (M @ pb["L_Foot"].head); fwd.z = 0; fwd.normalize()
NAMES = ["red", "orange", "yellow", "lime", "green", "teal", "cyan", "azure", "blue", "violet", "magenta", "pink"]
pts_all = []
for o in parts:
    n = int(o.name.split("_")[-1].split(".")[0]); hue = (n * 5 % 12) / 12; dark = (n // 12) % 2
    m = bpy.data.materials.new(o.name); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear()
    e = nt.nodes.new("ShaderNodeEmission"); e.inputs[0].default_value = (*colorsys.hsv_to_rgb(hue, 0.85, 0.45 if dark else 1.0), 1)
    nt.links.new(e.outputs[0], nt.nodes.new("ShaderNodeOutputMaterial").inputs[0]); o.data.materials.clear(); o.data.materials.append(m)
    pts = [o.matrix_world @ v.co for v in o.data.vertices]; pts_all += pts
    lo = Vector([min(p[i] for p in pts) for i in range(3)]); hi = Vector([max(p[i] for p in pts) for i in range(3)])
    side = (lo + hi) / 2; left = Vector((-fwd.y, fwd.x, 0))
    print("PART", n, ("dark " if dark else "") + NAMES[n * 5 % 12], "height %.2f..%.2f" % (lo.z, hi.z),
          "side %+.2f" % side.dot(left), "front %+.2f" % side.dot(fwd), "tris", len(o.data.polygons))
zs = [p.z for p in pts_all]; mid = (min(zs) + max(zs)) / 2; span = max(zs) - min(zs)
cam_d = bpy.data.cameras.new("c"); cam_d.type = "ORTHO"; cam_d.ortho_scale = span * 1.1; cam = bpy.data.objects.new("c", cam_d); sc.collection.objects.link(cam); sc.camera = cam
sc.render.engine = "CYCLES"; sc.cycles.samples = 4; sc.view_settings.view_transform = "Standard"; sc.render.resolution_x, sc.render.resolution_y = 700, 1000
w = bpy.data.worlds.new("w"); w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (0.1, 0.1, 0.1, 1); sc.world = w
for tag, yaw in (("front", 0), ("back", 180)):
    d = Matrix.Rotation(math.radians(yaw), 3, "Z") @ fwd; cam.location = Vector((0, 0, mid)) + d * 5
    cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler(); sc.render.filepath = out.replace(".png", f"_{tag}.png"); bpy.ops.render.render(write_still=True)
