"""A wide edge mask for a building (#2373): cadkit's baker draws edges a few centimetres wide, right for a panel and a
hairline on a 25 m hall. This bakes the same mask (Bevel-node normal turn, times a local AO that drops creases; the
recipe in tools/cadkit/cadkit/blender_bake_bpy.py, emit_edges) at a building's radius, with a low gain so it falls off
over the radius: high at the arris, fading 20-30 cm in. It bakes onto the UVs the game mesh already has.
blender -b --factory-startup --python-exit-code 1 -P bake_edges_bpy.py -- <hi.glb> <baked_low.glb> <out.png>
    [--size 4096] [--radius 0.3] [--gain 3] [--crease-cut 3] [--samples 32]"""
import argparse
import sys
import bpy

ap = argparse.ArgumentParser()
ap.add_argument("hi"); ap.add_argument("low"); ap.add_argument("out")
ap.add_argument("--size", type=int, default=4096)
ap.add_argument("--radius", type=float, default=0.3)
ap.add_argument("--gain", type=float, default=3.0)
ap.add_argument("--crease-cut", type=float, default=3.0)
ap.add_argument("--samples", type=int, default=32)
a = ap.parse_args(sys.argv[sys.argv.index("--") + 1:])

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = a.samples; sc.cycles.seed = 0
sc.render.bake.margin = 8
bpy.ops.import_scene.gltf(filepath=a.hi)
hi = [o for o in sc.objects if o.type == "MESH"][0]
bpy.ops.object.shade_smooth_by_angle(angle=0.55)
bpy.ops.import_scene.gltf(filepath=a.low)
lo = [o for o in bpy.context.selected_objects if o.type == "MESH"][0]

m = bpy.data.materials.new("EDGES"); m.use_nodes = True
nt = m.node_tree; nt.nodes.clear()
geo = nt.nodes.new("ShaderNodeNewGeometry")
bev = nt.nodes.new("ShaderNodeBevel"); bev.samples = 16; bev.inputs["Radius"].default_value = a.radius
dot = nt.nodes.new("ShaderNodeVectorMath"); dot.operation = "DOT_PRODUCT"
inv = nt.nodes.new("ShaderNodeMath"); inv.operation = "SUBTRACT"; inv.inputs[0].default_value = 1.0
mul = nt.nodes.new("ShaderNodeMath"); mul.operation = "MULTIPLY"; mul.inputs[1].default_value = a.gain; mul.use_clamp = True
ao = nt.nodes.new("ShaderNodeAmbientOcclusion"); ao.samples = 16; ao.only_local = True
ao.inputs["Distance"].default_value = a.radius * 1.5
pw = nt.nodes.new("ShaderNodeMath"); pw.operation = "POWER"; pw.inputs[1].default_value = a.crease_cut
conv = nt.nodes.new("ShaderNodeMath"); conv.operation = "MULTIPLY"
em = nt.nodes.new("ShaderNodeEmission"); out = nt.nodes.new("ShaderNodeOutputMaterial")
for x, y in ((ao.outputs["AO"], pw.inputs[0]), (geo.outputs["Normal"], dot.inputs[0]), (bev.outputs["Normal"], dot.inputs[1]),
             (dot.outputs["Value"], inv.inputs[1]), (inv.outputs[0], mul.inputs[0]), (mul.outputs[0], conv.inputs[0]),
             (pw.outputs[0], conv.inputs[1]), (conv.outputs[0], em.inputs["Color"]), (em.outputs[0], out.inputs["Surface"])):
    nt.links.new(x, y)
for s in hi.material_slots:
    s.material = m

img = bpy.data.images.new("edges_wide", a.size, a.size, alpha=False)
img.colorspace_settings.name = "Non-Color"
for slot in lo.material_slots:
    lm = slot.material; lm.use_nodes = True
    n = lm.node_tree.nodes.new("ShaderNodeTexImage"); n.image = img; lm.node_tree.nodes.active = n
bpy.ops.object.select_all(action="DESELECT")
hi.select_set(True); lo.select_set(True); bpy.context.view_layer.objects.active = lo
sc.render.bake.use_selected_to_active = True
sc.render.bake.cage_extrusion = 0.03
sc.render.bake.max_ray_distance = 0.15
bpy.ops.object.bake(type="EMIT")
img.filepath_raw = a.out; img.file_format = "PNG"; img.save()
print(f"[edges] {a.out}")
