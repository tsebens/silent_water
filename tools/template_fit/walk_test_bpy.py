"""Render a walk-cycle test of a rigged source mesh (the suit.blend that skin_source.py writes).

    blender -b <out_dir>/suit.blend -P walk_test_bpy.py -- <frames_dir>

Writes 24 frames from three views (tq, side, back) as <view>_<frame>.png. The cycle is written for a rig whose
rest pose has the arms about 45 degrees out (the hard suit); the feet are not planted, so they slide.
"""
import bpy, sys, math
from mathutils import Vector, Matrix
out = sys.argv[sys.argv.index("--") + 1]
N = 24
low = bpy.data.objects["Suit"]; arm = bpy.data.objects["CrewSkeleton"]
if "Source" in bpy.data.objects: bpy.data.objects["Source"].hide_render = True
sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 16; sc.cycles.use_denoising = False
sc.render.resolution_x, sc.render.resolution_y = 460, 660
w = bpy.data.worlds.new("W"); sc.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.35, 0.37, 0.40, 1)
sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN")); sun.data.energy = 3.0; sun.rotation_euler = (math.radians(50), 0, math.radians(30)); sc.collection.objects.link(sun)
cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam")); sc.collection.objects.link(cam); sc.camera = cam; cam.data.lens = 60
STEP = 0.445
bpy.ops.mesh.primitive_plane_add(size=40); floor = bpy.context.object
m = bpy.data.materials.new("floor"); m.use_nodes = True; nt = m.node_tree
tc = nt.nodes.new("ShaderNodeTexCoord"); mp = nt.nodes.new("ShaderNodeMapping"); ck = nt.nodes.new("ShaderNodeTexChecker")
ck.inputs["Scale"].default_value = 1.0 / STEP; ck.inputs["Color1"].default_value = (0.30, 0.32, 0.35, 1); ck.inputs["Color2"].default_value = (0.24, 0.26, 0.29, 1)
nt.links.new(tc.outputs["Object"], mp.inputs[0]); nt.links.new(mp.outputs[0], ck.inputs[0]); nt.links.new(ck.outputs[0], nt.nodes["Principled BSDF"].inputs["Base Color"])
floor.data.materials.append(m)

def look(yaw, dist=5.6, at=(0, 0, 0.98)):
    a = math.radians(yaw); cam.location = Vector(at) + Vector((dist * math.sin(a), -dist * math.cos(a), 0.5))
    cam.rotation_euler = (Vector(at) - cam.location).to_track_quat("-Z", "Y").to_euler()

def turn(bone, axis, deg):
    pb = arm.pose.bones[bone]; head = arm.matrix_world @ pb.head
    pb.matrix = Matrix.Translation(head) @ Matrix.Rotation(math.radians(deg), 4, axis) @ Matrix.Translation(-head) @ pb.matrix
    bpy.context.view_layer.update()

def leg(side, p):
    s = math.sin(2 * math.pi * p); c = math.cos(2 * math.pi * p)
    thigh = -4 - 26 * s
    knee = 6 + 44 * max(0.0, c) ** 1.5
    turn("thigh_" + side, "X", thigh); turn("shin_" + side, "X", knee); turn("foot_" + side, "X", -(thigh + knee) * 0.6)

for f in range(N):
    p = f / N; s = math.sin(2 * math.pi * p)
    arm.location = (0, 0, 0)
    for pb in arm.pose.bones: pb.matrix_basis = Matrix.Identity(4)
    bpy.context.view_layer.update()
    turn("hips", "Z", -4 * s); turn("hips", "Y", 2 * math.cos(2 * math.pi * p))
    turn("spine", "X", -4); turn("chest", "Z", 9 * s)
    turn("head", "Z", -5 * s)
    for side, sg, ph in (("R", 1, 0.0), ("L", -1, 0.5)):
        leg(side, p + ph)
        sw = math.sin(2 * math.pi * (p + ph))
        turn("upper_arm_" + side, "Y", sg * 30); turn("upper_arm_" + side, "X", 16 * sw)
        turn("forearm_" + side, "X", -18 + 8 * sw)
    dg = bpy.context.evaluated_depsgraph_get(); dg.update(); posed = low.evaluated_get(dg)
    arm.location.z = -min((posed.matrix_world @ v.co).z for v in posed.data.vertices)
    mp.inputs["Location"].default_value = (0, -2 * STEP * 2 * p, 0)
    bpy.context.view_layer.update()
    for view, yaw in (("tq", 35), ("side", 90), ("back", 155)):
        look(yaw); sc.render.filepath = f"{out}/{view}_{f:02d}.png"; bpy.ops.render.render(write_still=True)
print("DONE")
