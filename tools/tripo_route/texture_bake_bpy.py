"""Blender: bake Tripo's per-part textures from the textured original onto the 25k rigged model's shared atlas."""
import bpy, sys, os, math
from mathutils import Vector, Matrix
argv = sys.argv[sys.argv.index("--") + 1:]; hi_path, lo_path, out, size = argv[0], argv[1], argv[2], int(argv[3])
bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene
def imp(p):
    before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=p); return [o for o in bpy.data.objects if o not in before]
hi_all = imp(hi_path)
for o in hi_all: o.name = "TEX_" + o.name
lo_all = imp(lo_path)
hi = {o.name[4:]: o for o in hi_all if o.type == "MESH" and "tripo_part" in o.name}
low = sorted([o for o in lo_all if o.type == "MESH" and "tripo_part" in o.name], key=lambda o: o.name)
arm = next(o for o in lo_all if o.type == "ARMATURE")
for o in lo_all:
    if o.type == "MESH" and "tripo_part" not in o.name: o.hide_render = True
bpy.context.view_layer.update()
def bbox(obs):
    pts = [o.matrix_world @ Vector(c) for o in obs for c in o.bound_box]
    return Vector([min(p[i] for p in pts) for i in range(3)]), Vector([max(p[i] for p in pts) for i in range(3)])
(a0, a1), (b0, b1) = bbox(hi.values()), bbox(low)
off = ((b0 + b1) - (a0 + a1)) / 2; print("OFFSET", tuple(round(x, 5) for x in off), "SIZE hi", tuple(round(x, 4) for x in a1 - a0), "lo", tuple(round(x, 4) for x in b1 - b0))
for o in hi.values(): o.matrix_world = Matrix.Translation(off) @ o.matrix_world
bpy.context.view_layer.update()
def only(*obs, active=None):
    bpy.ops.object.select_all(action="DESELECT")
    for o in obs: o.select_set(True)
    bpy.context.view_layer.objects.active = active or obs[-1]

# camera, light
pb = arm.pose.bones; Mw = arm.matrix_world; Mi = Mw.inverted()
side = (Mw @ pb["L_Upperarm"].head) - (Mw @ pb["R_Upperarm"].head); side.z = 0; side.normalize(); fwd = Vector((side.y, -side.x, 0))
cam_d = bpy.data.cameras.new("cam"); cam_d.type = "ORTHO"; cam = bpy.data.objects.new("cam", cam_d); sc.collection.objects.link(cam); sc.camera = cam
sun_d = bpy.data.lights.new("sun", "SUN"); sun_d.energy = 2.5; sun_d.angle = 0.4; sun = bpy.data.objects.new("sun", sun_d); sc.collection.objects.link(sun)
sun.parent = cam; sun.rotation_euler = (math.radians(-35), math.radians(-30), 0)
w = bpy.data.worlds.new("w"); w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.8; sc.world = w
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 32; sc.cycles.use_denoising = False; sc.view_settings.view_transform = "Standard"
views = {"front": (0, 0.5, 1.12, 620, 900), "three_quarter": (40, 0.5, 1.12, 620, 900), "side": (90, 0.5, 1.12, 620, 900), "back": (180, 0.5, 1.12, 620, 900),
         "chest": (0, 0.74, 0.46, 800, 800), "pack": (180, 0.70, 0.46, 800, 800), "hips": (25, 0.45, 0.46, 800, 800)}
def shoot(tag, names=None, scale_mul=1.0, zc=None):
    if not os.environ.get("TRIPO_RENDERS"): return  # review aids
    for name, (yaw, z, scale, rw, rh) in views.items():
        if names and name not in names: continue
        d = Matrix.Rotation(math.radians(yaw), 3, "Z") @ fwd
        cam.location = Vector((0, 0, zc if zc is not None else z)) + d * 5; cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler(); cam_d.ortho_scale = scale * scale_mul
        sc.render.resolution_x, sc.render.resolution_y = rw, rh; sc.render.filepath = f"{out}/t_{tag}_{name}.png"; bpy.ops.render.render(write_still=True)
def show(h, l):
    for o in hi.values(): o.hide_render = not h
    for o in low: o.hide_render = not l
show(True, False); shoot("a_original")

# emit-bake base colour and metallic-roughness
base = bpy.data.images.new("basecolor", size, size, alpha=False)
mr = bpy.data.images.new("orm", size, size, alpha=False); mr.colorspace_settings.name = "Non-Color"; mr.generated_color = (1, 0.7, 0, 1)
lmat = low[0].data.materials[0]; lnt = lmat.node_tree; lbsdf = next(n for n in lnt.nodes if n.type == "BSDF_PRINCIPLED")
tb = lnt.nodes.new("ShaderNodeTexImage"); tb.image = base; tm = lnt.nodes.new("ShaderNodeTexImage"); tm.image = mr
def src_tex(mat, socket):
    b = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"); n = b.inputs[socket].links[0].from_node
    while n.type != "TEX_IMAGE": n = next(i.links[0].from_node for i in n.inputs if i.links)
    return n
def emit_from(mat, socket):
    nt = mat.node_tree; t = src_tex(mat, socket); outn = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
    e = nt.nodes.new("ShaderNodeEmission"); nt.links.new(t.outputs["Color"], e.inputs["Color"]); nt.links.new(e.outputs[0], outn.inputs["Surface"])
b = sc.render.bake; b.use_selected_to_active = True; b.cage_extrusion = 0.008; b.max_ray_distance = 0.02; b.margin = 6; b.use_clear = False
sc.cycles.samples = 1; show(True, True)
for socket, node in (("Base Color", tb), ("Roughness", tm)):
    lnt.nodes.active = node
    for h in hi.values(): emit_from(h.data.materials[0], socket)
    for o in low:
        only(hi[o.name], o, active=o); bpy.ops.object.bake(type="EMIT")
    print("BAKED", socket, flush=True)
base.filepath_raw = out + "/basecolor.png"; base.file_format = "PNG"; base.save()
mr.filepath_raw = out + "/orm.png"; mr.file_format = "PNG"; mr.save()
lnt.links.new(tb.outputs["Color"], lbsdf.inputs["Base Color"])
sep = lnt.nodes.new("ShaderNodeSeparateColor"); lnt.links.new(tm.outputs["Color"], sep.inputs["Color"])
lnt.links.new(sep.outputs["Green"], lbsdf.inputs["Roughness"]); lnt.links.new(sep.outputs["Blue"], lbsdf.inputs["Metallic"])
only(*low, arm, active=arm)
bpy.ops.export_scene.gltf(filepath=out + "/low_textured.glb", export_format="GLB", use_selection=True, export_skins=True,
                          export_tangents=True, export_animations=False, export_image_format="JPEG", export_image_quality=92)
sc.cycles.samples = 32; show(False, True); shoot("b_low")
def rot(bone, axis, deg):
    p = arm.pose.bones[bone]; bpy.context.view_layer.update(); W = Mw @ p.matrix; h = W.translation.copy()
    p.matrix = Mi @ Matrix.Translation(h) @ Matrix.Rotation(math.radians(deg), 4, axis) @ Matrix.Translation(-h) @ W; bpy.context.view_layer.update()
for bn, ax, deg in [("L_Upperarm", fwd, -70), ("L_Forearm", side, -60), ("R_Thigh", side, -55), ("R_Calf", side, 80), ("R_Upperarm", side, -50), ("Head", Vector((0, 0, 1)), 30), ("Spine01", Vector((0, 0, 1)), 15)]: rot(bn, ax, deg)
shoot("c_posed", names=("front", "three_quarter", "side", "back"), scale_mul=1.2, zc=0.58)
