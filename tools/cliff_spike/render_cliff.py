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
# with maps beside it (bake_cliff.py) the cliff is shown with them
baked = all(os.path.exists(os.path.join(src, f"cliff_{k}.png")) for k in ("normal", "ao", "edges")) and not os.environ.get("UNBAKED")
cliff_file = "cliff"
if baked:
    rock_b = mat("floor_rock"); nt = rock_b.node_tree
    def tex(kind):
        n = nt.nodes.new("ShaderNodeTexImage"); n.image = bpy.data.images.load(os.path.join(src, f"cliff_{kind}.png"))
        n.image.colorspace_settings.name = "Non-Color"; return n
    sep2 = nt.nodes.new("ShaderNodeSeparateColor"); comb = nt.nodes.new("ShaderNodeCombineColor")
    inv = nt.nodes.new("ShaderNodeMath"); inv.operation = "SUBTRACT"; inv.inputs[0].default_value = 1.0
    cre = nt.nodes.new("ShaderNodeMath"); cre.operation = "MULTIPLY"; cre.inputs[1].default_value = float(os.environ.get("AO_DARK", "0.8"))
    nt.links.new(tex("ao").outputs["Color"], inv.inputs[1]); nt.links.new(inv.outputs[0], cre.inputs[0])
    nm = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(tex("normal").outputs["Color"], nm.inputs["Color"])
    for n in list(nt.nodes):                             # edge wear stays on the vertex colours; crevice dark from the AO map
        if n.type == "ATTRIBUTE": nt.links.new(n.outputs["Color"], sep2.inputs[0])
        if n.type == "BUMP": nt.links.new(nm.outputs["Normal"], n.inputs["Normal"])
    nt.links.new(sep2.outputs[0], comb.inputs[0]); nt.links.new(cre.outputs[0], comb.inputs[1])
    for n in nt.nodes:
        if n.type == "SEPARATE_COLOR" and n != sep2: nt.links.new(comb.outputs[0], n.inputs[0])
for name in (["seabed"] if nocliff else ["seabed", "cliff"] + (["rockfall"] if os.path.exists(os.path.join(src, "rockfall.glb")) else [])):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(src, (cliff_file if name == "cliff" else name) + ".glb"))
    for o in set(bpy.data.objects) - before:
        if o.type == "MESH":
            for s in o.material_slots: s.material = sea if name == "seabed" else (rock_b if name == "cliff" and baked else rock)
            if name == "cliff" and float(os.environ.get("DECIMATE", "1")) < 1:
                import bmesh
                hi = o
                bm = bmesh.new(); bm.from_mesh(hi.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.001); bm.to_mesh(hi.data); bm.free()
                lo = hi.copy(); lo.data = hi.data.copy(); bpy.context.collection.objects.link(lo)
                m = lo.modifiers.new("d", "DECIMATE"); m.ratio = float(os.environ["DECIMATE"])
                bpy.context.view_layer.objects.active = lo; bpy.ops.object.modifier_apply(modifier="d")
                print("HIGH", len(hi.data.polygons), "LOW", len(lo.data.polygons))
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
        # let them fall and come to rest. Rocks collide as a rough hull of their own, and with a coarser copy of the
        # seabed (testing every rock against the full seabed mesh on every step was most of the cost).
        import bmesh, numpy as np
        t0 = time.time(); sc_ = bpy.context.scene
        gold = (1 + 5 ** 0.5) / 2; kk = np.arange(32)
        zz = 1 - 2 * (kk + 0.5) / 32; rr = np.sqrt(1 - zz * zz); dirs = np.stack([rr * np.cos(2 * np.pi * kk / gold), rr * np.sin(2 * np.pi * kk / gold), zz], 1)
        proxy = {}
        for name, me in lib.items():                     # the hull of the rock's furthest points in 32 directions
            vv = np.array([v_.co[:] for v_ in me.vertices]); pick = np.unique(np.argmax(vv @ dirs.T, axis=0))
            bm = bmesh.new()
            for q_ in vv[pick]: bm.verts.new(q_)
            bmesh.ops.convex_hull(bm, input=bm.verts)
            pm = bpy.data.meshes.new(name + "_hull"); bm.to_mesh(pm); bm.free(); proxy[name] = pm
        colliders = []; coarse = None
        for o in static:
            if o.name.startswith("seabed") or "seabed" in o.data.name:
                c_ = o.copy(); c_.data = o.data.copy(); bpy.context.collection.objects.link(c_)
                md = c_.modifiers.new("d", "DECIMATE"); md.ratio = float(os.environ.get("COARSE", "0.08"))
                bpy.context.view_layer.objects.active = c_; bpy.ops.object.modifier_apply(modifier="d")
                colliders.append(c_); c_.hide_render = True; coarse = c_; print('COARSE seabed', len(o.data.polygons), '->', len(c_.data.polygons))
            else:
                colliders.append(o)
        for o, p in zip(rocks, places): o.data = proxy[p["rock"]]
        frames = int(os.environ.get("SETTLE_FRAMES", "150"))
        sc_.frame_set(0)
        bpy.ops.rigidbody.world_add(); rw = sc_.rigidbody_world
        if rw.collection is None: rw.collection = bpy.data.collections.new("rb")
        rw.substeps_per_frame = int(os.environ.get("SUBSTEPS", "8")); rw.solver_iterations = int(os.environ.get("ITERS", "15"))
        rw.point_cache.frame_start = 1; rw.point_cache.frame_end = frames; sc_.frame_end = frames
        for o in colliders:
            rw.collection.objects.link(o); o.rigid_body.type = "PASSIVE"; o.rigid_body.collision_shape = "MESH"; o.rigid_body.friction = 0.9
            o.rigid_body.collision_margin = 0.0
        for o, p in zip(rocks, places):
            rw.collection.objects.link(o); b_ = o.rigid_body; b_.type = "ACTIVE"; b_.collision_shape = "CONVEX_HULL"
            b_.mass = 500.0 * p["size"] ** 2; b_.friction = 0.9; b_.restitution = 0.0; b_.linear_damping = 0.35; b_.angular_damping = 0.6
            b_.collision_margin = 0.01; b_.use_deactivation = True
        prev = None
        for f_ in range(1, frames + 1):
            sc_.frame_set(f_)
            if f_ % 10 == 0:                             # stop once nearly all of them are at rest
                dg = bpy.context.evaluated_depsgraph_get()
                now = [o.evaluated_get(dg).matrix_world.translation.copy() for o in rocks]
                if prev is not None and f_ >= 40:
                    still = sum(1 for a_, b2, p in zip(now, prev, places) if (a_ - b2).length < 0.03 * max(1.0, p["size"]))
                    if still >= 0.93 * len(rocks): break
                prev = now
        dg = bpy.context.evaluated_depsgraph_get()
        mats = [o.evaluated_get(dg).matrix_world.copy() for o in rocks]
        bpy.ops.rigidbody.world_remove()
        for o, mw in zip(rocks, mats): o.matrix_world = mw
        print(f"SETTLE {len(rocks)} rocks, {f_} frames", flush=True)
        if coarse is not None: bpy.data.objects.remove(coarse)
        print('COLLIDERS', [(o.name, len(o.data.polygons)) for o in colliders if o != coarse])
        final = [o.matrix_world.copy() for o in rocks]
        for o, p in zip(rocks, places): o.data = lib[p["rock"]]
        moved = []
        for o, mw, p in zip(rocks, final, places):
            before = (Cm @ Matrix.Translation(p["at"]) @ Cm.inverted()).translation
            moved.append((mw.translation - before).length); o.matrix_world = mw
        json.dump([[list(r_) for r_ in mw] for mw in final], open(settled, "w"))
        moved.sort()
        print(f"SETTLED {len(rocks)} rocks in {time.time() - t0:.0f}s; moved median {moved[len(moved) // 2]:.2f} m, max {moved[-1]:.1f} m, lowest z {min(mw.translation.z for mw in final):.1f}")
    # a rock that tunnelled through the thin seabed goes back to rest where it started
    from mathutils import Vector
    def ground(x, y):
        best = None
        for o in static:
            inv = o.matrix_world.inverted()
            ok, loc, _n, _i = o.ray_cast(inv @ Vector((x, y, 500.0)), inv.to_3x3() @ Vector((0, 0, -1)))
            if ok:
                z = (o.matrix_world @ loc).z
                best = z if best is None else max(best, z)
        return best
    lost = 0
    for o, p in zip(rocks, places):
        t_ = o.matrix_world.translation; g = ground(t_.x, t_.y)
        if g is None or t_.z < g - 0.6 * p["size"] - 0.3:
            lost += 1
            m0 = Cm @ Matrix.Translation(p["at"]) @ Cm.inverted(); g0 = ground(m0.translation.x, m0.translation.y)
            if g0 is None: o.hide_render = True; continue
            mw = o.matrix_world.copy(); mw.translation = Vector((m0.translation.x, m0.translation.y, g0 + 0.3 * p["size"])); o.matrix_world = mw
    print(f"RESEATED {lost} of {len(rocks)} rocks that ended under the ground")
    # a rock has to rest on something: the ground or the cliff just under it, or a rock that does. The rest (flung
    # clear when two started overlapping, or still in the air when the drop ended) are taken out.
    from mathutils import kdtree
    live = [i_ for i_, o in enumerate(rocks) if not o.hide_render]
    rad = {}; held = set()
    for i_ in live:
        o = rocks[i_]; mw = o.matrix_world; c = mw.translation
        zs = [(mw @ v_.co).z for v_ in o.data.vertices]; rad[i_] = max((mw @ v_.co - c).length for v_ in o.data.vertices)
        gap = None
        for s_ in static:
            inv = s_.matrix_world.inverted()
            for dx, dy in ((0, 0), (0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5)):
                q_ = Vector((c.x + dx * rad[i_], c.y + dy * rad[i_], c.z))
                ok, loc, _n, _i = s_.ray_cast(inv @ q_, inv.to_3x3() @ Vector((0, 0, -1)))
                if ok:
                    g_ = min(zs) - (s_.matrix_world @ loc).z
                    gap = g_ if gap is None else min(gap, g_)
        if gap is not None and gap < 0.25 * rad[i_] + 0.1: held.add(i_)
    kd = kdtree.KDTree(len(live))
    for k_, i_ in enumerate(live): kd.insert(rocks[i_].matrix_world.translation, k_)
    kd.balance(); rmax = max(rad.values(), default=0.0); todo = list(held)
    while todo:
        i_ = todo.pop()
        for _co, k_, dist in kd.find_range(rocks[i_].matrix_world.translation, rad[i_] + rmax):
            j_ = live[k_]
            if j_ not in held and dist < 0.8 * (rad[i_] + rad[j_]): held.add(j_); todo.append(j_)
    for i_ in live:
        if i_ not in held: rocks[i_].hide_render = True
    print(f"REMOVED {len(live) - len(held)} of {len(live)} rocks resting on nothing")
objs = [o for o in bpy.data.objects if o.type == "MESH"]
w = bpy.data.worlds.new("w"); w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.02, 0.06, 0.08, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.7
sc = bpy.context.scene; sc.world = w
def sun(rot, e, col):
    bpy.ops.object.light_add(type="SUN", rotation=rot); l = bpy.context.object.data; l.energy = e; l.color = col; l.angle = 0.06
info = eval(open(os.path.join(src, "view.txt")).read())
v = Vector((info["v"][0], -info["v"][1], 0)); u = Vector((info["u"][0], -info["u"][1], 0))   # glTF z -> Blender -y
cc = info.get("c", [0, 0]); mid = Vector((cc[0], -cc[1], info["ymid"]))
key = (-(v * 0.5 + u * 0.6) + Vector((0, 0, -0.75))).normalized()                              # light travels this way
bpy.ops.object.light_add(type="SUN"); L = bpy.context.object; L.rotation_euler = (-key).to_track_quat("Z", "Y").to_euler()
L.data.energy = 3.0; L.data.color = (0.8, 0.95, 1.0); L.data.angle = 0.06
fill = (v * -0.3 + u * -0.8 + Vector((0, 0, -0.4))).normalized()
bpy.ops.object.light_add(type="SUN"); L2 = bpy.context.object; L2.rotation_euler = (-fill).to_track_quat("Z", "Y").to_euler(); L2.data.energy = 0.5
bpy.ops.object.camera_add(); cam = bpy.context.object; sc.camera = cam; cam.data.lens = 28; cam.data.clip_end = 8000
sc.render.engine = "CYCLES"; sc.cycles.samples = 24; sc.cycles.use_denoising = True
sc.render.resolution_x = 1800; sc.render.resolution_y = 1000; sc.view_settings.view_transform = "Filmic"
views = {"wide": (v * 105 + u * 45 + Vector((0, 0, 22)), mid), "along": (v * 38 + u * -95 + Vector((0, 0, 4)), mid + u * 10), "near": (v * 30 + u * 12 + Vector((0, 0, -4)), mid + u * -6 + Vector((0, 0, 3)))}
views["front"] = (v * 175 + u * 15 + Vector((0, 0, 12)), mid + Vector((0, 0, -4)))
views["up"] = (v * 70 + u * -35 + Vector((0, 0, -22)), mid + Vector((0, 0, 6)))
views["high"] = (v * 110 + u * 20 + Vector((0, 0, 115)), mid)
views["high2"] = (v * -110 + u * -20 + Vector((0, 0, 115)), mid)
views["low2"] = (v * -120 + u * 30 + Vector((0, 0, 8)), mid + Vector((0, 0, -8)))
views["close"] = (v * 42 + u * -30 + Vector((0, 0, -7)), mid + u * 12 + Vector((0, 0, 1)))
for n_, d_ in (("rim1", v), ("rim2", u), ("rim3", -v), ("rim4", -u)):     # down onto the rim of a ring, a quarter at a time
    views[n_] = (d_ * 62 + Vector((0, 0, 50)), mid + d_ * 26 + Vector((0, 0, 15)))
VS = float(os.environ.get("VIEW_SCALE", "1"))         # a landform built with SCALE: the same views from that much further out
views = {k_: (p_ * VS, mid + (t_ - mid) * VS) for k_, (p_, t_) in views.items()}
if "seam" in info:                                     # where a ring's two ends meet
    sm_ = info["seam"]; sp = Vector((sm_[0], -sm_[1], info["ymid"])); sn = Vector((sm_[2], -sm_[3], 0))
    views["seam"] = (sp - mid + sn * 95 * VS + Vector((0, 0, 10 * VS)), sp)
if os.environ.get("CAM"):                              # CAM=x,y,z,tx,ty,tz: a camera at a world point (y up), looking at another
    rc = info.get("rect_c", [0.0, 0.0])
    q_ = [float(a_) for a_ in os.environ["CAM"].split(",")]
    w2b = lambda x_, y_, z_: Vector((x_ - rc[0], -(z_ - rc[1]), y_))
    views["cam"] = (w2b(*q_[:3]) - mid, w2b(*q_[3:]))
for name, (pos, tgt) in views.items():
    if name not in os.environ.get("VIEWS", "wide,along,near").split(","): continue
    cam.location = mid + pos
    cam.rotation_euler = (cam.location - tgt).to_track_quat("Z", "Y").to_euler()
    sc.render.filepath = f"{out}_{name}.png"
    bpy.ops.render.render(write_still=True)
