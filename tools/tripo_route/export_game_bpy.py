"""Blender: re-export the rigged low-poly in the game's frame (feet on Y=0, front toward +Z, given height), without textures.
Args: <in.glb> <out.glb> <height> [<caps> <u> <v> <half> [<gaiters>]]. Part numbers are comma-separated (#2283).
<caps>: the open edges of those parts are closed with cap faces, so an overlapping part that moves away shows a surface,
not a hole. <gaiters>: part:bone pairs (3:Spine02,4:R_Thigh@5); where such a part's open edge meets its neighbour (the part after
the @, or the torso, part 0), a second
ring of vertices is added on the edge and bound to that bone; the strip between the two rings has no area at rest and stretches into a sleeve when the
part moves away, so the joint stays closed without the part itself stretching. Caps and gaiters take their UVs inside the
atlas patch cap_texels.py painted as dark rubber (its CAP_UV line gives u, v and half)."""
import bpy, bmesh, sys, math
from mathutils import kdtree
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
if len(argv) > 3:
    caps = {int(x) for x in argv[3].split(",") if x != "-"}; cu, cv, half = float(argv[4]), float(argv[5]), float(argv[6])
    for o in low:
        if int(o.name.split("_")[-1].split(".")[0]) not in caps: continue
        bm = bmesh.new(); bm.from_mesh(o.data); uvl = bm.loops.layers.uv.active
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)  # the file splits vertices at UV seams; weld to find the real rim
        rim = [e for e in bm.edges if e.is_boundary]
        # a fan from the middle of each connected run of rim edges (Blender's hole fill gives up on these long, bent rims)
        new = []; left = set(rim)
        while left:
            run = []; todo = [left.pop()]
            while todo:
                e = todo.pop(); run.append(e)
                for v in e.verts:
                    for e2 in v.link_edges:
                        if e2 in left: left.remove(e2); todo.append(e2)
            if len(run) < 3: continue
            vs = {v for e in run for v in e.verts}; mid = bm.verts.new(sum((v.co for v in vs), Vector()) / len(vs))
            for e in run: new.append(bm.faces.new((e.verts[0], e.verts[1], mid)))
        for e in rim: e.smooth = False  # a hard rim: the cap does not round the plate's edge shading
        pts = [l.vert.co for f in new for l in f.loops]
        lo = Vector([min(p[i] for p in pts) for i in range(3)]) if pts else Vector(); size = max(max(p[i] for p in pts) - lo[i] for i in range(3)) if pts else 1.0
        for f in new:
            f.smooth = True
            for l in f.loops:  # spread over the patch by position, so the UVs are not degenerate (glTF v runs down, Blender's up)
                q = (l.vert.co - lo) / size
                l[uvl].uv = (cu + (q.x * 2 - 1) * half * 0.9, 1.0 - (cv + (q.z * 2 - 1) * half * 0.9))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(o.data); bm.free(); print("CAPPED", o.name, len(rim), "rim edges,", len(new), "cap triangles")
if len(argv) > 7:
    part_of = lambda o: int(o.name.split("_")[-1].split(".")[0])
    def tree(part):
        t = next(o for o in low if part_of(o) == part); k = kdtree.KDTree(len(t.data.vertices))
        for i, v in enumerate(t.data.vertices): k.insert(t.matrix_world @ v.co, i)
        k.balance(); return k
    anchors = {int(x.split(":")[0]): x.split(":")[1] for x in argv[7].split(",")}
    trees = {n: tree(n) for n in {int(a.split("@")[1]) if "@" in a else 0 for a in anchors.values()}}  # before any part changes
    for o in low:
        if part_of(o) not in anchors: continue
        bone, _, against = anchors[part_of(o)].partition("@"); kd = trees[int(against or 0)]
        group = o.vertex_groups[bone].index if bone in o.vertex_groups else o.vertex_groups.new(name=bone).index
        bm = bmesh.new(); bm.from_mesh(o.data); uvl = bm.loops.layers.uv.active; dl = bm.verts.layers.deform.verify()
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
        near = lambda v: kd.find(o.matrix_world @ v.co)[2] < 0.03
        seam = [e for e in bm.edges if e.is_boundary and near(e.verts[0]) and near(e.verts[1])]
        vs = {v for e in seam for v in e.verts}; mid = sum((v.co for v in vs), Vector()) / max(len(vs), 1); twin = {}
        for v in vs:  # the anchored ring: a hair inside the edge, so the strip has a facing at rest
            t = bm.verts.new(v.co + (mid - v.co).normalized() * 0.002); t[dl].clear(); t[dl][group] = 1.0; twin[v] = t
        for e in seam:
            a, b = e.verts; f = bm.faces.new((a, b, twin[b], twin[a])); f.smooth = True
            for l in f.loops: l[uvl].uv = (cu + (0.5 if l.vert in twin else -0.5) * half, 1.0 - cv)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(o.data); bm.free(); print("GAITER", o.name, len(seam), "seam edges")
mat = bpy.data.materials.new("suit"); arm.name = "Armature"
for o in low: o.data.materials.clear(); o.data.materials.append(mat)
bpy.ops.export_scene.gltf(filepath=dst, export_format="GLB", use_selection=True, export_skins=True, export_tangents=True, export_animations=False)
bpy.context.view_layer.update()
pts = [o.matrix_world @ Vector(c) for o in low for c in o.bound_box]
print("BOUNDS", [round(min(p[i] for p in pts), 3) for i in range(3)], [round(max(p[i] for p in pts), 3) for i in range(3)])
