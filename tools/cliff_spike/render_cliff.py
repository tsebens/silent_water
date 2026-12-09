"""blender -b -P render_cliff.py -- <dir with cliff.glb, seabed.glb> <out prefix> [nocliff]"""
import bpy, sys, os, math
from mathutils import Vector
a = sys.argv[sys.argv.index("--") + 1:]
src, out = a[0], a[1]
nocliff = len(a) > 2 and a[2] == "nocliff"
bpy.ops.wm.read_factory_settings(use_empty=True)
os.environ.setdefault("COVER_MODE", "silt"); os.environ.setdefault("CRACK", "0.12"); os.environ.setdefault("BANK", "0.0")
code = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "rock_render.py")).read()
exec(code[code.index("ROLE = {"):code.index("mats = {r: mat(r) for r in ROLE}")])
rock = mat("floor_rock")
sea = bpy.data.materials.new("sea"); sea.use_nodes = True
b = sea.node_tree.nodes["Principled BSDF"]; b.inputs["Base Color"].default_value = (0.196, 0.294, 0.29, 1); b.inputs["Roughness"].default_value = 0.9
for name in (["seabed"] if nocliff else ["seabed", "cliff"] + (["rockfall"] if os.path.exists(os.path.join(src, "rockfall.glb")) else [])):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(src, name + ".glb"))
    for o in set(bpy.data.objects) - before:
        if o.type == "MESH":
            for s in o.material_slots: s.material = sea if name == "seabed" else rock
            if name == "cliff" and float(os.environ.get("DECIMATE", "1")) < 1:
                import bmesh
                hi = o
                bm = bmesh.new(); bm.from_mesh(hi.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.001); bm.to_mesh(hi.data); bm.free()
                lo = hi.copy(); lo.data = hi.data.copy(); bpy.context.collection.objects.link(lo)
                m = lo.modifiers.new("d", "DECIMATE"); m.ratio = float(os.environ["DECIMATE"])
                bpy.context.view_layer.objects.active = lo; bpy.ops.object.modifier_apply(modifier="d")
                print("HIGH", len(hi.data.polygons), "LOW", len(lo.data.polygons))
                if os.environ.get("BAKE"):
                    for p in hi.data.polygons: p.use_smooth = True
                    hi.data.set_sharp_from_angle(angle=math.radians(float(os.environ.get("HI_SHARP", "16"))))
                    for p in lo.data.polygons: p.use_smooth = True
                    lo.data.set_sharp_from_angle(angle=math.radians(float(os.environ.get("LO_SHARP", "28"))))
                    bpy.ops.object.select_all(action="DESELECT"); lo.select_set(True); bpy.context.view_layer.objects.active = lo
                    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
                    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.002); bpy.ops.object.mode_set(mode="OBJECT")
                    size = int(os.environ.get("BAKE_SIZE", "4096"))
                    img = bpy.data.images.new("cliff_normal", size, size, alpha=False, float_buffer=False); img.colorspace_settings.name = "Non-Color"
                    nt = rock.node_tree; tex = nt.nodes.new("ShaderNodeTexImage"); tex.image = img; nt.nodes.active = tex
                    sc0 = bpy.context.scene; sc0.render.engine = "CYCLES"; sc0.cycles.samples = 1
                    hi.select_set(True)
                    bpy.ops.object.bake(type="NORMAL", use_selected_to_active=True, cage_extrusion=0.35, max_ray_distance=1.2, margin=8)
                    img.filepath_raw = out + "_normal.png"; img.file_format = "PNG"; img.save()
                    nm = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(tex.outputs["Color"], nm.inputs["Color"])
                    for n in nt.nodes:
                        if n.type == "BUMP": nt.links.new(nm.outputs["Normal"], n.inputs["Normal"])
                else:
                    for p in lo.data.polygons: p.use_smooth = False
                bpy.data.objects.remove(hi)
            if name == "seabed":
                for p in o.data.polygons: p.use_smooth = True
rf = os.path.join(src, "rockfall.json")
if os.path.exists(rf) and not nocliff:
    import json, time
    from mathutils import Matrix
    static = [o for o in bpy.data.objects if o.type == "MESH"]
    places = json.load(open(rf)); lib = {}
    for name in sorted({p["rock"] for p in places}):
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=os.path.join(src, "rocks", name + ".glb"))
        new = [o for o in set(bpy.data.objects) - before]
        best = max((o for o in new if o.type == "MESH"), key=lambda o: len(o.data.polygons))
        lib[name] = best.data
        for o in new: bpy.data.objects.remove(o)
    Cm = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))   # glTF (y up) to Blender (z up)
    settled = os.path.join(src, "rockfall_settled.json")
    rocks = []
    for i, p in enumerate(places):
        o = bpy.data.objects.new(f"rock_{i}", lib[p["rock"]]); bpy.context.collection.objects.link(o)
        m = p["m"]; at = p["at"]
        M = Matrix(((m[0][0], m[0][1], m[0][2], at[0]), (m[1][0], m[1][1], m[1][2], at[1]), (m[2][0], m[2][1], m[2][2], at[2]), (0, 0, 0, 1)))
        o.matrix_world = Cm @ M @ Cm.inverted()
        for sl in o.material_slots: sl.material = rock
        rocks.append(o)
    if os.path.exists(settled) and not os.environ.get("RESETTLE"):
        for o, mw in zip(rocks, json.load(open(settled))): o.matrix_world = Matrix(mw)
    else:
        # let them fall and come to rest: simple hulls for the rocks, the cliff and the seabed as they are
        t0 = time.time(); sc_ = bpy.context.scene
        bpy.ops.rigidbody.world_add(); rw = sc_.rigidbody_world
        if rw.collection is None: rw.collection = bpy.data.collections.new("rb")
        rw.substeps_per_frame = 8; rw.solver_iterations = 15
        frames = int(os.environ.get("SETTLE_FRAMES", "150")); rw.point_cache.frame_end = frames; sc_.frame_end = frames
        for o in static:
            rw.collection.objects.link(o); o.rigid_body.type = "PASSIVE"; o.rigid_body.collision_shape = "MESH"; o.rigid_body.friction = 0.9
            o.rigid_body.collision_margin = 0.0
        for o, p in zip(rocks, places):
            rw.collection.objects.link(o); b_ = o.rigid_body; b_.type = "ACTIVE"; b_.collision_shape = "CONVEX_HULL"
            b_.mass = 500.0 * p["size"] ** 2; b_.friction = 0.9; b_.restitution = 0.0; b_.linear_damping = 0.35; b_.angular_damping = 0.6
            b_.collision_margin = 0.01; b_.use_deactivation = True
        for f_ in range(1, frames + 1): sc_.frame_set(f_)
        dg = bpy.context.evaluated_depsgraph_get()
        final = [o.evaluated_get(dg).matrix_world.copy() for o in rocks]
        bpy.ops.rigidbody.world_remove()
        moved = []
        for o, mw, p in zip(rocks, final, places):
            before = (Cm @ Matrix.Translation(p["at"]) @ Cm.inverted()).translation
            moved.append((mw.translation - before).length); o.matrix_world = mw
        json.dump([[list(r_) for r_ in mw] for mw in final], open(settled, "w"))
        moved.sort()
        print(f"SETTLED {len(rocks)} rocks in {time.time() - t0:.0f}s; moved median {moved[len(moved) // 2]:.2f} m, max {moved[-1]:.1f} m, lowest z {min(mw.translation.z for mw in final):.1f}")
objs = [o for o in bpy.data.objects if o.type == "MESH"]
w = bpy.data.worlds.new("w"); w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.02, 0.06, 0.08, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.7
sc = bpy.context.scene; sc.world = w
def sun(rot, e, col):
    bpy.ops.object.light_add(type="SUN", rotation=rot); l = bpy.context.object.data; l.energy = e; l.color = col; l.angle = 0.06
info = eval(open(os.path.join(src, "view.txt")).read())
v = Vector((info["v"][0], -info["v"][1], 0)); u = Vector((info["u"][0], -info["u"][1], 0))   # glTF z -> Blender -y
mid = Vector((0, 0, info["ymid"]))
key = (-(v * 0.5 + u * 0.6) + Vector((0, 0, -0.75))).normalized()                              # light travels this way
bpy.ops.object.light_add(type="SUN"); L = bpy.context.object; L.rotation_euler = (-key).to_track_quat("Z", "Y").to_euler()
L.data.energy = 3.0; L.data.color = (0.8, 0.95, 1.0); L.data.angle = 0.06
fill = (v * -0.3 + u * -0.8 + Vector((0, 0, -0.4))).normalized()
bpy.ops.object.light_add(type="SUN"); L2 = bpy.context.object; L2.rotation_euler = (-fill).to_track_quat("Z", "Y").to_euler(); L2.data.energy = 0.5
bpy.ops.object.camera_add(); cam = bpy.context.object; sc.camera = cam; cam.data.lens = 28; cam.data.clip_end = 2000
sc.render.engine = "CYCLES"; sc.cycles.samples = 24; sc.cycles.use_denoising = True
sc.render.resolution_x = 1800; sc.render.resolution_y = 1000; sc.view_settings.view_transform = "Filmic"
views = {"wide": (v * 105 + u * 45 + Vector((0, 0, 22)), mid), "along": (v * 38 + u * -95 + Vector((0, 0, 4)), mid + u * 10), "near": (v * 30 + u * 12 + Vector((0, 0, -4)), mid + u * -6 + Vector((0, 0, 3)))}
views["close"] = (v * 42 + u * -30 + Vector((0, 0, -7)), mid + u * 12 + Vector((0, 0, 1)))
for name, (pos, tgt) in views.items():
    if name not in os.environ.get("VIEWS", "wide,along,near").split(","): continue
    cam.location = mid + pos
    cam.rotation_euler = (cam.location - tgt).to_track_quat("Z", "Y").to_euler()
    sc.render.filepath = f"{out}_{name}.png"
    bpy.ops.render.render(write_still=True)
