"""blender -b -P render.py -- <dir of glbs> <prefix> <out.png> [cell metres]: a row-grid look render, dim key light."""
import bpy, sys, glob, os, math
from mathutils import Vector
a = sys.argv[sys.argv.index("--") + 1:]
src, prefix, out = a[0], a[1], a[2]
cell = float(a[3]) if len(a) > 3 else 5.0
bpy.ops.wm.read_factory_settings(use_empty=True)
files = sorted(glob.glob(os.path.join(src, prefix + "_*.glb")))
cols = 5
ROLE = {"floor_rock": (0.263, 0.271, 0.271), "floor_rock_light": (0.42, 0.44, 0.44), "floor_rock_black": (0.102, 0.106, 0.106)}
COVER = tuple(float(x) for x in os.environ.get("COVER", "0.196,0.294,0.29").split(","))
COVER_ON = os.environ.get("COVER_ON", "1") == "1"
def mat(role):
    m = bpy.data.materials.new(role); m.use_nodes = True
    nt = m.node_tree; b = nt.nodes["Principled BSDF"]; N = nt.nodes.new; L = nt.links.new
    att = N("ShaderNodeAttribute"); att.attribute_name = "Color"
    sep = N("ShaderNodeSeparateColor"); L(att.outputs["Color"], sep.inputs[0])
    geo = N("ShaderNodeNewGeometry")
    def noise(scale, detail=2.0):
        n = N("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = scale; n.inputs["Detail"].default_value = detail
        L(geo.outputs["Position"], n.inputs["Vector"]); return n.outputs["Fac"]
    def math(op, a, b=None, c=None):
        n = N("ShaderNodeMath"); n.operation = op
        for i, v in enumerate((a, b, c)):
            if v is None: continue
            if isinstance(v, (int, float)): n.inputs[i].default_value = v
            else: L(v, n.inputs[i])
        return n.outputs[0]
    def ss(lo, hi, x):
        n = N("ShaderNodeMapRange"); n.interpolation_type = "SMOOTHSTEP"
        n.inputs["From Min"].default_value = lo; n.inputs["From Max"].default_value = hi; L(x, n.inputs["Value"]); return n.outputs[0]
    def mix(f, c1, c2):
        n = N("ShaderNodeMixRGB")
        for i, v in ((0, f), (1, c1), (2, c2)):
            if isinstance(v, tuple): n.inputs[i].default_value = (*v, 1)
            elif isinstance(v, (int, float)): n.inputs[i].default_value = v
            else: L(v, n.inputs[i])
        return n.outputs[0]
    base = mix(math("MULTIPLY", noise(1.3, 3.0), 0.45), ROLE[role], tuple(c * 0.55 for c in ROLE[role]))
    # relief: a cell pattern of cracks, each crack a dark line with a light lip, and a bump to match
    vor = N("ShaderNodeTexVoronoi"); vor.feature = "DISTANCE_TO_EDGE"; vor.inputs["Scale"].default_value = float(os.environ.get("CRACK", "1.1"))
    wob = N("ShaderNodeVectorMath"); wob.operation = "ADD"; L(geo.outputs["Position"], wob.inputs[0])
    nz = N("ShaderNodeTexNoise"); nz.inputs["Scale"].default_value = 1.5; L(geo.outputs["Position"], nz.inputs["Vector"])
    sc2 = N("ShaderNodeVectorMath"); sc2.operation = "SCALE"; L(nz.outputs["Color"], sc2.inputs[0]); sc2.inputs["Scale"].default_value = 0.5
    L(sc2.outputs[0], wob.inputs[1]); L(wob.outputs[0], vor.inputs["Vector"])
    dist = vor.outputs["Distance"]
    crack = math("SUBTRACT", 1.0, ss(0.0, 0.02, dist))
    lip = math("MULTIPLY", math("SUBTRACT", 1.0, ss(0.02, 0.09, dist)), math("SUBTRACT", 1.0, crack))
    wear = ss(0.45, 0.62, math("ADD", sep.outputs[0], math("MULTIPLY", math("SUBTRACT", noise(7.0, 3.0), 0.5), 0.8)))
    wear = math("MAXIMUM", wear, math("MULTIPLY", lip, 0.22))
    col = mix(wear, base, ROLE["floor_rock_light"])
    col = mix(math("MAXIMUM", sep.outputs[1], math("MULTIPLY", crack, 0.4)), col, ROLE["floor_rock_black"])
    bump = N("ShaderNodeBump"); bump.inputs["Strength"].default_value = 0.25; bump.inputs["Distance"].default_value = 0.05
    L(ss(0.0, 0.1, dist), bump.inputs["Height"]); L(bump.outputs[0], b.inputs["Normal"])
    MODE = os.environ.get("COVER_MODE", "none")
    sz = N("ShaderNodeSeparateXYZ"); L(geo.outputs["Normal"], sz.inputs[0])
    if MODE == "growth":
        up = math("ADD", sz.outputs["Z"], math("MULTIPLY", math("SUBTRACT", noise(1.6, 4.0), 0.5), 0.7))
        col = mix(math("MULTIPLY", ss(0.80, 0.88, up), 0.92), col, (0.0, 0.41, 0.35))
    if MODE == "silt":
        up = math("ADD", sz.outputs["Z"], math("MULTIPLY", math("SUBTRACT", noise(2.5, 3.0), 0.5), 0.35))
        pz = N("ShaderNodeSeparateXYZ"); L(geo.outputs["Position"], pz.inputs[0])
        bank = math("SUBTRACT", 1.0, ss(0.0, float(os.environ.get("BANK", "0.5")), math("ADD", pz.outputs["Z"], math("MULTIPLY", math("SUBTRACT", noise(0.8, 2.0), 0.5), 0.6))))
        cov = math("MAXIMUM", math("MULTIPLY", ss(0.35, 0.75, up), 0.85), bank)
        if float(os.environ.get("BANK", "0.5")) <= 0.0:
            cov = math("MULTIPLY", ss(0.55, 0.85, up), 0.8)
        col = mix(cov, col, (0.196, 0.294, 0.29))
    L(col, b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.5
    return m
mats = {r: mat(r) for r in ROLE}
for i, f in enumerate(files):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=f)
    for o in set(bpy.data.objects) - before:
        if o.type != "MESH" or o.name.endswith("-convcol"):
            bpy.data.objects.remove(o); continue
        for s in o.material_slots:
            s.material = mats.get(s.material.name.split(".")[0], mats["floor_rock"])
        o.location = Vector(((i % cols) * cell, -(i // cols) * cell * 1.1, 0))
rows = (len(files) + cols - 1) // cols
bpy.ops.mesh.primitive_plane_add(size=400, location=(0, 0, 0))
g = bpy.context.object; gm = bpy.data.materials.new("g"); gm.use_nodes = True
gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.05, 0.06, 0.06, 1)
gm.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.9
g.data.materials.append(gm)
w = bpy.data.worlds.new("w"); w.use_nodes = True
w.node_tree.nodes["Background"].inputs[0].default_value = (0.02, 0.05, 0.06, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.6
sc = bpy.context.scene; sc.world = w
def sun(rot, e, col):
    bpy.ops.object.light_add(type="SUN", rotation=rot); l = bpy.context.object.data; l.energy = e; l.color = col; l.angle = 0.05
sun((math.radians(50), 0, math.radians(140)), 2.6, (0.8, 0.95, 1.0))
sun((math.radians(70), 0, math.radians(-60)), 0.5, (1.0, 0.8, 0.6))
cx, cy = (cols - 1) * cell / 2, -(rows - 1) * cell * 1.1 / 2
bpy.ops.object.camera_add(); cam = bpy.context.object; sc.camera = cam
cam.data.type = "ORTHO"; cam.data.ortho_scale = cols * cell * 1.02
d = Vector((0.0, -1.0, 0.62)).normalized()
cam.location = Vector((cx, cy, cell * 0.12)) + d * 200
cam.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
sc.render.engine = "CYCLES"; sc.cycles.samples = 24; sc.cycles.use_denoising = True
sc.render.resolution_x = 2000; sc.render.resolution_y = int(2000 * rows * 0.62 / cols * 1.1) + 60
sc.view_settings.view_transform = "Filmic"
sc.render.filepath = out
bpy.ops.render.render(write_still=True)
