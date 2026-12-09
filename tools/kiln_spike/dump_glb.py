"""Dump every mesh of a GLB as world-space triangles (glTF frame: y up). blender -b -P dump_glb.py -- <in.glb> <out.npz>"""
import sys
import bpy, numpy as np
a = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=a[0])
out = {}
for ob in bpy.context.scene.objects:
    if ob.type != "MESH":
        continue
    me = ob.data
    me.calc_loop_triangles()
    v = np.array([ob.matrix_world @ p.co for p in me.vertices], np.float64).reshape(-1, 3)
    t = np.array([lt.vertices[:] for lt in me.loop_triangles], np.int32).reshape(-1, 3)
    out[ob.name + "|v"] = np.stack([v[:, 0], v[:, 2], -v[:, 1]], 1)      # Blender z-up back to glTF y-up
    out[ob.name + "|t"] = t
np.savez_compressed(a[1], **out)
print("dumped", len(out) // 2, "meshes")
