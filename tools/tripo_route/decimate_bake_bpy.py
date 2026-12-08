"""Blender: decimate the rigged parts model (weights kept), unwrap to one atlas, bake normals from the original, export, render."""
import bpy, sys, math, json
from mathutils import Vector, Matrix
argv = sys.argv[sys.argv.index("--") + 1:]
src, out, target, size = argv[0], argv[1], int(argv[2]), int(argv[3])
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene

def imp():
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=src, merge_vertices=True)
    return [o for o in bpy.data.objects if o not in before]
hi_all = imp()
for o in hi_all: o.name = "HI_" + o.name
lo_all = imp()
low = sorted([o for o in lo_all if o.type == "MESH" and "tripo_part" in o.name], key=lambda o: o.name)
arm = next(o for o in lo_all if o.type == "ARMATURE")
hi = {o.name[3:]: o for o in hi_all if o.type == "MESH" and "tripo_part" in o.name}
tris = lambda o: sum(len(p.vertices) - 2 for p in o.data.polygons)
def only(*obs, active=None):
    bpy.ops.object.select_all(action="DESELECT")
    for o in obs: o.select_set(True)
    bpy.context.view_layer.objects.active = active or obs[-1]

# 1. decimate, budget by area
area = {o: sum(p.area for p in o.data.polygons) for o in low}; tot = sum(area.values()); report = {}
for o in low:
    before = tris(o); budget = max(150, int(target * area[o] / tot))
    only(o)
    m = o.modifiers.new("dec", "DECIMATE"); m.ratio = budget / before
    bpy.ops.object.modifier_move_to_index(modifier="dec", index=0); bpy.ops.object.modifier_apply(modifier="dec")
    bpy.ops.mesh.customdata_custom_splitnormals_clear()
    bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
    bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)
    for p in o.data.polygons: p.use_smooth = True
    unw = sum(1 for v in o.data.vertices if not v.groups)
    report[o.name] = dict(before=before, after=tris(o), verts=len(o.data.vertices), unweighted=unw)
    while o.data.uv_layers: o.data.uv_layers.remove(o.data.uv_layers[0])
    o.data.uv_layers.new(name="UVMap")
print("DECIMATED", json.dumps(report)); print("TOTAL", sum(r["after"] for r in report.values()))

# 2. one shared atlas
only(*low); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.003)
bpy.ops.uv.select_all(action="SELECT"); bpy.ops.uv.pack_islands(margin=0.003)
bpy.ops.object.mode_set(mode="OBJECT")

# 3. bake
img = bpy.data.images.new("hard_suit_normal", size, size, alpha=False); img.colorspace_settings.name = "Non-Color"
img.generated_color = (0.5, 0.5, 1.0, 1.0)
mat = bpy.data.materials.new("suit"); mat.use_nodes = True; nt = mat.node_tree
bsdf = nt.nodes["Principled BSDF"]; bsdf.inputs["Base Color"].default_value = (0.6, 0.6, 0.6, 1); bsdf.inputs["Roughness"].default_value = 0.7
tex = nt.nodes.new("ShaderNodeTexImage"); tex.image = img; nt.nodes.active = tex
plain = bpy.data.materials.new("plain"); plain.use_nodes = True
plain.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.6, 0.6, 0.6, 1); plain.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.7
for o in low: o.data.materials.clear(); o.data.materials.append(mat)
for o in hi.values(): o.data.materials.clear(); o.data.materials.append(plain)
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 1
b = sc.render.bake; b.use_selected_to_active = True; b.cage_extrusion = 0.008; b.max_ray_distance = 0.02; b.margin = 4; b.use_clear = False
for o in low:
    only(hi[o.name], o, active=o); bpy.ops.object.bake(type="NORMAL"); print("BAKED", o.name, flush=True)
img.filepath_raw = out + "/hard_suit_normal.png"; img.file_format = "PNG"; img.save()
nm = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(tex.outputs["Color"], nm.inputs["Color"]); nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])

# 4. export the rigged low-poly
only(*low, arm, active=arm)
bpy.ops.export_scene.gltf(filepath=out + "/hard_suit_rigged_25k.glb", export_format="GLB", use_selection=True, export_skins=True,
                          export_tangents=True, export_animations=False)

# 5. renders
pb = arm.pose.bones; M = arm.matrix_world
fwd = (M @ pb["L_ToeBase"].head) - (M @ pb["L_Foot"].head); fwd.z = 0; fwd.normalize(); print("FORWARD", tuple(fwd))
cam_d = bpy.data.cameras.new("cam"); cam_d.type = "ORTHO"; cam = bpy.data.objects.new("cam", cam_d); sc.collection.objects.link(cam); sc.camera = cam
sun_d = bpy.data.lights.new("sun", "SUN"); sun_d.energy = 3.0; sun_d.angle = 0.3; sun = bpy.data.objects.new("sun", sun_d); sc.collection.objects.link(sun)
sun.parent = cam; sun.rotation_euler = (math.radians(-35), math.radians(-30), 0)
w = bpy.data.worlds.new("w"); w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.45; sc.world = w
sc.cycles.samples = 24; sc.cycles.use_denoising = False; sc.render.film_transparent = False; sc.view_settings.view_transform = "Standard"
views = {"front": (0, 0.5, 1.12, 620, 900), "three_quarter": (40, 0.5, 1.12, 620, 900), "back": (180, 0.5, 1.12, 620, 900),
         "chest": (0, 0.74, 0.46, 800, 800), "pack": (180, 0.70, 0.46, 800, 800), "hips": (25, 0.45, 0.46, 800, 800)}
def shoot(tag):
    for name, (yaw, z, scale, rw, rh) in views.items():
        d = Matrix.Rotation(math.radians(yaw), 3, "Z") @ fwd; c = Vector((0, 0, z))
        cam.location = c + d * 5; cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler(); cam_d.ortho_scale = scale
        sc.render.resolution_x, sc.render.resolution_y = rw, rh; sc.render.filepath = f"{out}/r_{tag}_{name}.png"; bpy.ops.render.render(write_still=True)
def show(h, l):
    for o in hi.values(): o.hide_render = not h
    for o in low: o.hide_render = not l
show(True, False); shoot("a_original")
show(False, True)
for o in low: o.data.materials[0] = plain
shoot("b_low_plain")
for o in low: o.data.materials[0] = mat
shoot("c_low_normalmap")
