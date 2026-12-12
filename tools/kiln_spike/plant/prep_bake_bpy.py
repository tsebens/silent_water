"""Turn a kiln GLB of many parts into the two meshes cadkit's baker wants (#2373):
- <out>/<stem>.glb: every part joined into one mesh (its materials kept as slots): the game mesh;
- <out>/<stem>_hi.glb: the same with every part's edges bevelled before the join: the high-poly the normal, AO and
  edge maps are baked from.
blender -b --factory-startup --python-exit-code 1 -P prep_bake_bpy.py -- <kiln.glb> <out_dir> <stem> [bevel_m] [weld_m]
`weld_m` (off by default) merges each part's vertices closer than that first. A GLB with flat-shaded faces has its
vertices split at every edge, which the bevel reads as open borders and leaves alone: the structure kit's models
(tools/structure_kit) need it, at about 0.001."""
import sys
from pathlib import Path
import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

a = sys.argv[sys.argv.index("--") + 1:]
src, out, stem = a[0], Path(a[1]), a[2]
bevel_m = float(a[3]) if len(a) > 3 else 0.05
weld_m = float(a[4]) if len(a) > 4 else 0.0
out.mkdir(parents=True, exist_ok=True)


def load():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=src)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.make_single_user(object=True, obdata=True)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if weld_m > 0.0:
        for o in meshes:
            bm = bmesh.new(); bm.from_mesh(o.data)
            bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=weld_m)
            bm.to_mesh(o.data); bm.free()
    return meshes


def inside(tree: BVHTree, p: Vector) -> bool:
    """Ray parity: an odd number of crossings along +X means `p` is inside that closed part."""
    hits, o, d = 0, p.copy(), Vector((1.0, 0.0013, 0.0007)).normalized()
    while True:
        loc, _, _, _ = tree.ray_cast(o, d)
        if loc is None:
            return hits % 2 == 1
        hits += 1
        o = loc + d * 1e-4


def cull_hidden(meshes, ground: float = -0.2) -> int:
    """Delete each part's faces that are buried in another part or wholly under the seabed (Blender Z is up)."""
    trees = []
    for o in meshes:
        bm = bmesh.new(); bm.from_mesh(o.data); bm.transform(o.matrix_world)
        trees.append(BVHTree.FromBMesh(bm)); bm.free()
    gone = 0
    for i, o in enumerate(meshes):
        bm = bmesh.new(); bm.from_mesh(o.data)
        dead = []
        for f in bm.faces:
            ws = [o.matrix_world @ v.co for v in f.verts]
            if max(w.z for w in ws) < ground:
                dead.append(f); continue
            c = o.matrix_world @ f.calc_center_median()
            n = (o.matrix_world.to_3x3() @ f.normal).normalized()
            probes = [c] + [c.lerp(w, 0.85) for w in ws[:4]]
            probes = [q + n * 0.01 for q in probes]
            if any(all(inside(t, q) for q in probes) for j, t in enumerate(trees) if j != i):
                dead.append(f)
        gone += len(dead)
        bmesh.ops.delete(bm, geom=dead, context="FACES")
        bm.to_mesh(o.data); bm.free()
    print(f"[prep] culled {gone} hidden faces")
    return gone


def join_export(meshes, path):
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = stem
    for o in [o for o in bpy.context.scene.objects if o.type != "MESH"]:
        bpy.data.objects.remove(o)
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(path), use_selection=True, export_format="GLB", export_apply=True,
                              export_yup=True, export_materials="EXPORT")
    print(f"[prep] {path.name}: {sum(len(p.vertices) - 2 for p in ob.data.polygons)} triangles")


meshes = load()
cull_hidden(meshes)
join_export(meshes, out / f"{stem}.glb")
meshes = load()
for o in meshes:
    longest = max(o.dimensions)
    m = o.modifiers.new("Bevel", "BEVEL")
    m.width = min(bevel_m, 0.2 * min(d for d in o.dimensions if d > 1e-4))
    m.segments = 4
    m.limit_method = "ANGLE"
    m.harden_normals = False
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.modifier_apply(modifier="Bevel")
cull_hidden(meshes)
join_export(meshes, out / f"{stem}_hi.glb")
