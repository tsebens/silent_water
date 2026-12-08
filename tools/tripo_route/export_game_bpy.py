"""Blender: re-export the rigged low-poly in the game's frame (feet on Y=0, front toward +Z, given height), without textures."""
import bpy, sys, math
from mathutils import Vector
argv = sys.argv[sys.argv.index("--") + 1:]; src, dst, height = argv[0], argv[1], float(argv[2])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
low = [o for o in bpy.data.objects if o.type == "MESH" and "tripo_part" in o.name]
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
for o in list(bpy.data.objects):
    if o.type == "MESH" and o not in low: bpy.data.objects.remove(o)
pb = arm.pose.bones; Mw = arm.matrix_world
side = (Mw @ pb["L_Upperarm"].head) - (Mw @ pb["R_Upperarm"].head); side.z = 0; side.normalize(); fwd = Vector((side.y, -side.x, 0))
yaw = math.atan2(-1.0, 0.0) - math.atan2(fwd.y, fwd.x)   # turn the front to Blender -Y, which is glTF +Z
zs = [(o.matrix_world @ Vector(c)).z for o in low for c in o.bound_box]; k = height / (max(zs) - min(zs))
arm.rotation_mode = "XYZ"; arm.rotation_euler.z += yaw; arm.scale *= k; arm.location.z -= min(zs) * k
bpy.ops.object.select_all(action="DESELECT")
for o in low + [arm]: o.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
mat = bpy.data.materials.new("hard_suit_tripo"); arm.name = "Armature"
for o in low: o.data.materials.clear(); o.data.materials.append(mat)
bpy.ops.export_scene.gltf(filepath=dst, export_format="GLB", use_selection=True, export_skins=True, export_tangents=True, export_animations=False)
bpy.context.view_layer.update()
pts = [o.matrix_world @ Vector(c) for o in low for c in o.bound_box]
print("BOUNDS", [round(min(p[i] for p in pts), 3) for i in range(3)], [round(max(p[i] for p in pts), 3) for i in range(3)])
