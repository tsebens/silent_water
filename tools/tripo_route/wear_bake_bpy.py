"""Blender: bake ambient occlusion and the convex-edge (curvature) mask from the high-poly parts onto the low-poly atlas.
The edge mask is cadkit's (tools/cadkit/cadkit/blender_bake_bpy.py, emit_edges): a Bevel node finds every edge and a
short-range AO drops the concave creases."""
import bpy, sys
argv = sys.argv[sys.argv.index("--") + 1:]
hi_path, lo_path, out, size = argv[0], argv[1], argv[2], int(argv[3])
radius, gain, crease, samples = float(argv[4]), float(argv[5]), float(argv[6]), int(argv[7])
bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene
def imp(p):
    before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=p, merge_vertices=True); return [o for o in bpy.data.objects if o not in before]
hi_all = imp(hi_path)
for o in hi_all: o.name = "HI_" + o.name
lo_all = imp(lo_path)
hi = {o.name[3:]: o for o in hi_all if o.type == "MESH" and "tripo_part" in o.name}
low = sorted([o for o in lo_all if o.type == "MESH" and "tripo_part" in o.name], key=lambda o: o.name)
for o in hi_all + lo_all:
    if o.type == "MESH" and "tripo_part" not in o.name: o.hide_render = True
def only(*obs, active=None):
    bpy.ops.object.select_all(action="DESELECT")
    for o in obs: o.select_set(True)
    bpy.context.view_layer.objects.active = active or obs[-1]
def edges_material():
    m = bpy.data.materials.new("EDGES"); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear()
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    bev = nt.nodes.new("ShaderNodeBevel"); bev.samples = 16; bev.inputs["Radius"].default_value = radius
    dot = nt.nodes.new("ShaderNodeVectorMath"); dot.operation = "DOT_PRODUCT"
    inv = nt.nodes.new("ShaderNodeMath"); inv.operation = "SUBTRACT"; inv.inputs[0].default_value = 1.0
    mul = nt.nodes.new("ShaderNodeMath"); mul.operation = "MULTIPLY"; mul.inputs[1].default_value = gain; mul.use_clamp = True
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion"); ao.samples = 16; ao.only_local = True; ao.inputs["Distance"].default_value = radius * 3.0
    pw = nt.nodes.new("ShaderNodeMath"); pw.operation = "POWER"; pw.inputs[1].default_value = crease
    conv = nt.nodes.new("ShaderNodeMath"); conv.operation = "MULTIPLY"
    em = nt.nodes.new("ShaderNodeEmission"); outn = nt.nodes.new("ShaderNodeOutputMaterial")
    L = nt.links.new
    L(ao.outputs["AO"], pw.inputs[0]); L(geo.outputs["Normal"], dot.inputs[0]); L(bev.outputs["Normal"], dot.inputs[1])
    L(dot.outputs["Value"], inv.inputs[1]); L(inv.outputs[0], mul.inputs[0]); L(mul.outputs[0], conv.inputs[0])
    L(pw.outputs[0], conv.inputs[1]); L(conv.outputs[0], em.inputs["Color"]); L(em.outputs[0], outn.inputs["Surface"])
    return m
plain = bpy.data.materials.new("plain"); plain.use_nodes = True
lmat = bpy.data.materials.new("target"); lmat.use_nodes = True; tex = lmat.node_tree.nodes.new("ShaderNodeTexImage"); lmat.node_tree.nodes.active = tex
for o in low: o.data.materials.clear(); o.data.materials.append(lmat)
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.seed = 0
b = sc.render.bake; b.use_selected_to_active = True; b.cage_extrusion = 0.008; b.max_ray_distance = 0.02; b.margin = 6; b.use_clear = False
for kind in ("edges", "ao"):
    img = bpy.data.images.new("hard_suit_" + kind, size, size, alpha=False); img.colorspace_settings.name = "Non-Color"
    img.generated_color = (0, 0, 0, 1) if kind == "edges" else (1, 1, 1, 1); tex.image = img
    m = edges_material() if kind == "edges" else plain
    for o in hi.values(): o.data.materials.clear(); o.data.materials.append(m)
    sc.cycles.samples = 4 if kind == "edges" else samples
    for o in low:
        for other in low: other.hide_render = other is not o   # the other low parts must not occlude the high-poly
        only(hi[o.name], o, active=o); bpy.ops.object.bake(type="EMIT" if kind == "edges" else "AO")
    img.filepath_raw = f"{out}/hard_suit_{kind}.png"; img.file_format = "PNG"; img.save(); print("BAKED", kind, flush=True)
