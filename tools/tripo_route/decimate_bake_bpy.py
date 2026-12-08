"""Blender: decimate the rigged parts model (weights kept), unwrap to one atlas, bake normals from the original, export, render.
Args: <rigged.glb> <out_dir> <triangles> <bake_size> [xatlas|smart]. The unwrap is xatlas by default (few large charts);
it needs the xatlas and numpy packages for Blender's Python, in the folder named by XATLAS_SITE
(uv pip install --python-version 3.11 --target <dir> xatlas numpy). "smart" is Blender's Smart UV Project, the first
trial's unwrap (very fragmented)."""
import bpy, bmesh, sys, os, math, json
from mathutils import Vector, Matrix
argv = sys.argv[sys.argv.index("--") + 1:]
src, out, target, size = argv[0], argv[1], int(argv[2]), int(argv[3])
unwrap = argv[4] if len(argv) > 4 else "xatlas"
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
def unwrap_smart():
    only(*low); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.003)
    bpy.ops.uv.select_all(action="SELECT"); bpy.ops.uv.pack_islands(margin=0.003)
    bpy.ops.object.mode_set(mode="OBJECT")

def unwrap_xatlas():
    """All parts into one xatlas atlas. xatlas returns, per part, new vertices (split at chart seams) and the triangles
    re-indexed to them in the same order, so each face corner takes its UV straight from the new index."""
    sys.path.insert(0, os.environ["XATLAS_SITE"])
    import numpy as np, xatlas
    atlas = xatlas.Atlas()
    for o in low:
        me = o.data
        assert all(len(p.vertices) == 3 for p in me.polygons), o.name + " is not triangles"
        pos = np.empty(len(me.vertices) * 3, dtype=np.float32); me.vertices.foreach_get("co", pos)
        nor = np.empty(len(me.vertices) * 3, dtype=np.float32); me.vertices.foreach_get("normal", nor)
        tri = np.empty(len(me.polygons) * 3, dtype=np.int32); me.polygons.foreach_get("vertices", tri)
        w = np.array(o.matrix_world.to_3x3().to_scale())  # parts share one scale; world size keeps texel density even
        atlas.add_mesh(pos.reshape(-1, 3) * w, tri.reshape(-1, 3).astype(np.uint32), nor.reshape(-1, 3))
    co = xatlas.ChartOptions(); po = xatlas.PackOptions()
    po.resolution = min(size, 2048); po.padding = 4; po.bilinear = True; po.rotate_charts = True
    atlas.generate(chart_options=co, pack_options=po)
    print("XATLAS", json.dumps(dict(charts=atlas.chart_count, width=atlas.width, height=atlas.height, utilization=float(atlas.utilization))))
    for i, o in enumerate(low):
        vmap, idx, uvs = atlas[i]; me = o.data
        assert len(idx) == len(me.polygons)
        flat = uvs[idx.reshape(-1)].astype(np.float32)  # per corner, in polygon order
        loops = np.empty(len(me.loops), dtype=np.int32); me.polygons.foreach_get("loop_start", loops[:len(me.polygons)])
        out_uv = np.empty((len(me.loops), 2), dtype=np.float32)
        starts = loops[:len(me.polygons)]
        for k in range(3): out_uv[starts + k] = flat[k::3]
        me.uv_layers[0].data.foreach_set("uv", out_uv.reshape(-1))
        me.update()

(unwrap_xatlas if unwrap == "xatlas" else unwrap_smart)()

def uv_stats():
    """Islands (connected in UV space) and the share of the sheet the triangles cover."""
    islands = 0; cover = 0.0
    for o in low:
        bm = bmesh.new(); bm.from_mesh(o.data); uvl = bm.loops.layers.uv.active
        parent = {}
        def find(x):
            while parent.setdefault(x, x) != x: parent[x] = parent[parent[x]]; x = parent[x]
            return x
        for f in bm.faces:
            keys = [(l.vert.index, round(l[uvl].uv.x, 5), round(l[uvl].uv.y, 5)) for l in f.loops]
            for k in keys[1:]: parent[find(k)] = find(keys[0])
            a, b, c = (l[uvl].uv for l in f.loops); cover += abs((b - a).cross(c - a)) / 2
        islands += len({find(k) for k in list(parent)}); bm.free()
    return dict(islands=islands, coverage=round(cover, 3))
print("UVSTATS", unwrap, json.dumps(uv_stats()), flush=True)

# 3. bake
img = bpy.data.images.new("normal", size, size, alpha=False); img.colorspace_settings.name = "Non-Color"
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
img.filepath_raw = out + "/normal.png"; img.file_format = "PNG"; img.save()
nm = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(tex.outputs["Color"], nm.inputs["Color"]); nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])

# 4. export the rigged low-poly
only(*low, arm, active=arm)
bpy.ops.export_scene.gltf(filepath=out + "/low.glb", export_format="GLB", use_selection=True, export_skins=True,
                          export_tangents=True, export_animations=False)

# 5. renders (review aids; set TRIPO_RENDERS=1 to make them)
if not os.environ.get("TRIPO_RENDERS"): raise SystemExit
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
