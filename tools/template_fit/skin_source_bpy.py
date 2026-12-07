"""Blender side of skin_source.py: reduce, bake, bind and pose an image-to-3D figure (#2266). See skin_source.py."""
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.kdtree import KDTree

argv = sys.argv[sys.argv.index("--") + 1:]
SRC, TEMPLATE, LABELS, RIG, OUT, TRIS, MAP = argv[0], Path(argv[1]), argv[2], argv[3], Path(argv[4]), int(argv[5]), int(argv[6])
OUT.mkdir(parents=True, exist_ok=True)
SIDED = ("shoulder", "upper_arm", "forearm", "hand", "thigh", "shin", "foot")


def to_blender(c: np.ndarray) -> np.ndarray:
    """Crew frame (Y up, front +Z) to Blender's (Z up, front -Y)."""
    return np.stack([c[..., 0], -c[..., 2], c[..., 1]], axis=-1)


def coords(obj) -> np.ndarray:
    v = np.empty(len(obj.data.vertices) * 3, np.float32); obj.data.vertices.foreach_get("co", v)
    return v.reshape(-1, 3)


def only(obj, also=None) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    for o in ([also] if also else []) + [obj]:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obj


# 1. The source mesh, moved into the crew frame.
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
only(meshes[0])
for o in meshes:
    o.select_set(True)
if len(meshes) > 1:
    bpy.ops.object.join()
high = bpy.context.view_layer.objects.active
bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
info = json.loads((TEMPLATE / "template.json").read_text())
b = coords(high)
g = np.stack([b[:, 0], b[:, 2], -b[:, 1]], axis=1)                       # Blender back to the file's own axes
crew = (g - np.array(info["centre"])) * info["scale"] * (np.array([-1.0, 1.0, -1.0]) if info.get("bow_plus_z") else 1.0)
high.data.vertices.foreach_set("co", to_blender(crew).astype(np.float32).ravel()); high.data.update()
high.name = "Source"

# 2. A reduced copy with its own texture layout.
only(high); bpy.ops.object.duplicate()
low = bpy.context.view_layer.objects.active; low.name = "Suit"
low.data.materials.clear()
while low.data.uv_layers:
    low.data.uv_layers.remove(low.data.uv_layers[0])
bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.mesh.remove_doubles(threshold=1e-5); bpy.ops.object.mode_set(mode="OBJECT")
mod = low.modifiers.new("Reduce", "DECIMATE"); mod.ratio = TRIS / max(len(low.data.polygons), 1)
bpy.ops.object.modifier_apply(modifier=mod.name)
# The rig's bones.
rig = json.loads(Path(RIG).read_text())
bones = []
for bn in rig["bones"]:
    if bn["name"].endswith("_R"):
        for side, sx in (("R", 1.0), ("L", -1.0)):
            flip = np.array([sx, 1.0, 1.0])
            par = bn.get("parent", "")
            bones.append({"name": bn["name"][:-1] + side, "parent": par[:-1] + side if par.endswith("_R") else par,
                          "head": np.array(bn["head"]) * flip, "tail": np.array(bn["tail"]) * flip})
    else:
        bones.append({"name": bn["name"], "parent": bn.get("parent", ""), "head": np.array(bn["head"], float), "tail": np.array(bn["tail"], float)})

# 5. Which bone each vertex follows.
vb = coords(low); vc = np.stack([vb[:, 0], vb[:, 2], -vb[:, 1]], axis=1)
bone_names = [bn["name"] for bn in bones]
owner = np.zeros(len(vc), int)
mix = {}                                                       # vertex -> (second bone, its share), on a ramp between two bones


def seg_dist(p: np.ndarray, a: np.ndarray, c: np.ndarray) -> float:
    t = np.clip(np.dot(p - a, c - a) / np.dot(c - a, c - a), 0, 1)
    return float(np.linalg.norm(p - a - t * (c - a)))


def by_labels() -> None:
    """The label of the nearest point on the colour-coded twin, then position along a limb."""
    z = np.load(LABELS); lp, ll, names = z["pts"].astype(float), z["label"], [str(n) for n in z["names"]]
    lp *= rig.get("height_m", 1.0) / rig.get("labels_height_m", rig.get("height_m", 1.0))
    joint = {bn["name"]: bn for bn in rig["bones"]}
    sh = np.array(joint["upper_arm_R"]["head"]); el = np.array(joint["forearm_R"]["head"]); wr = np.array(joint["hand_R"]["head"])
    swing = math.radians(rig.get("arm_swing_deg", 0.0))        # the twin's arms hang closer in: swing them out to match
    limb = np.isin(ll, [names.index("arm"), names.index("hand")])
    d = lp[limb] - sh
    lp[limb] = sh + np.stack([d[:, 0] * math.cos(swing) - d[:, 1] * math.sin(swing), d[:, 0] * math.sin(swing) + d[:, 1] * math.cos(swing), d[:, 2]], axis=1)
    tree = KDTree(len(lp))
    for i, p in enumerate(lp):
        tree.insert(Vector(p), i)
    tree.balance()
    for i, p in enumerate(vc):
        q = np.array([abs(p[0]), p[1], p[2]])
        part = names[ll[tree.find(Vector(q))[1]]]
        if part == "arm":
            name = "upper_arm" if seg_dist(q, sh, el) <= seg_dist(q, el, wr) else "forearm"
        elif part in rig["bands"]:
            name = next(b for top, b in rig["bands"][part] if q[1] < top)
        else:
            name = rig["labels"][part]
        side = "_R" if p[0] >= 0 else "_L"
        for r in rig.get("ramps", []):
            if part == r["part"] and name == r["low"] and q[1] > r["from"]:
                hi = r["high"] + (side if r["high"] in SIDED else "")
                mix[i] = (bone_names.index(hi), float(np.clip((q[1] - r["from"]) / (r["to"] - r["from"]), 0, 1)))
        if name in SIDED:
            name += side
        owner[i] = bone_names.index(name)


def by_capsules() -> None:
    """By hand: the bone whose capsule is nearest, counting distance in radii; a box overrides."""
    radius = {}
    for bn in rig["bones"]:
        for n in ([bn["name"][:-1] + "R", bn["name"][:-1] + "L"] if bn["name"].endswith("_R") else [bn["name"]]):
            radius[n] = bn.get("radius", 0.0)
    live = [(k, bn) for k, bn in enumerate(bones) if radius[bn["name"]] > 0]
    v = vc.astype(float)
    best = np.full(len(v), np.inf)
    for k, bn in live:
        a, c = bn["head"], bn["tail"]
        t = np.clip((v - a) @ (c - a) / np.dot(c - a, c - a), 0, 1)
        d = np.linalg.norm(v - a - t[:, None] * (c - a), axis=1) / radius[bn["name"]]
        near = d < best
        owner[near] = k; best[near] = d[near]
    for box in rig.get("boxes", []):
        inside = np.all((v >= np.array(box["min"])) & (v <= np.array(box["max"])), axis=1)
        owner[inside] = bone_names.index(box["bone"])


by_capsules() if LABELS == "none" else by_labels()

# Cut the welds. An image-to-3D mesh is one skin: an arm hanging against the body is fused to it, and would drag a
# sheet of surface with it when it moves. A face whose corners follow bones that do not meet at a joint is removed,
# and the hole it leaves on each side is closed.
if rig.get("cut_welds"):
    import bmesh
    parent = {bn["name"]: bn["parent"] for bn in bones}
    head = {bn["name"]: bn["head"] for bn in bones}
    reach = {}
    for bn in rig["bones"]:
        for n in ([bn["name"][:-1] + "R", bn["name"][:-1] + "L"] if bn["name"].endswith("_R") else [bn["name"]]):
            reach[n] = rig.get("joint_reach", 1.8) * bn.get("radius", 0.0)

    def joined(a: int, b: int, centre: np.ndarray) -> bool:
        if a == b:
            return True
        na, nb = bone_names[a], bone_names[b]
        if not na.startswith(SIDED) and not nb.startswith(SIDED):
            return True                                        # head, trunk and backpack are one column
        for child, other in ((na, nb), (nb, na)):
            p = parent[child]
            while p.startswith("shoulder"):
                p = parent[p]
            if p == other:                                     # a limb meets the trunk only round its joint
                limb_root = child.startswith(("upper_arm", "thigh"))
                return not (limb_root and reach[child] > 0) or float(np.linalg.norm(centre - head[child])) <= reach[child]
        return False

    def welded(bm) -> list:
        out = []
        for f in bm.faces:
            ids = [v.index for v in f.verts]
            centre = vc[ids].mean(0)
            if not all(joined(owner[i], owner[j], centre) for k, i in enumerate(ids) for j in ids[k + 1:]):
                out.append(f)
        return out

    bm = bmesh.new(); bm.from_mesh(low.data); bm.verts.ensure_lookup_table()
    tag = bm.verts.layers.int.new("was")                       # each vertex's number before the cut
    for v in bm.verts:
        v[tag] = v.index
    cut = welded(bm)
    bmesh.ops.delete(bm, geom=cut, context="FACES_ONLY")
    bmesh.ops.delete(bm, geom=[e for e in bm.edges if e.is_wire], context="EDGES")
    bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
    bm.verts.index_update(); bm.verts.ensure_lookup_table()
    was = np.array([v[tag] for v in bm.verts])
    owner = owner[was]; vc = vc[was]; mix = {i: mix[o] for i, o in enumerate(was) if o in mix}
    again = welded(bm)                                         # a patch that bridged the two sides again
    bmesh.ops.delete(bm, geom=again, context="FACES_ONLY")
    bmesh.ops.delete(bm, geom=[e for e in bm.edges if e.is_wire], context="EDGES")
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
    bm.verts.index_update()
    was2 = np.array([v[tag] for v in bm.verts])                # the second cut can drop vertices too
    back = {o: i for i, o in enumerate(was)}
    sel = np.array([back[o] for o in was2])
    owner = owner[sel]; vc = vc[sel]; mix = {i: mix[o] for i, o in enumerate(sel) if o in mix}
    bm.to_mesh(low.data); bm.free(); low.data.update()
    print("WELDS", len(cut), "faces cut,", len(again), "left open")

np.save(OUT / "owner.npy", owner)

bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.mesh.normals_make_consistent(inside=False)
bpy.ops.uv.smart_project(angle_limit=math.radians(85), island_margin=0.003)
bpy.ops.object.mode_set(mode="OBJECT"); bpy.ops.object.shade_smooth()
low.data.validate()
print("REDUCED", len(high.data.polygons), "->", len(low.data.polygons))


# 3. Bake the source's surface onto the reduced copy.
scene = bpy.context.scene
scene.render.engine = "CYCLES"; scene.cycles.device = "CPU"; scene.cycles.samples = 1
scene.render.bake.use_selected_to_active = True; scene.render.bake.cage_extrusion = 0.012; scene.render.bake.max_ray_distance = 0.03
scene.render.bake.margin = 8
mat = bpy.data.materials.new("Suit"); mat.use_nodes = True; low.data.materials.append(mat)
nodes, links = mat.node_tree.nodes, mat.node_tree.links
shader = nodes["Principled BSDF"]
images = {}
for kind in ("colour", "normal", "roughness", "metallic"):
    img = bpy.data.images.new(f"suit_{kind}", MAP, MAP, alpha=False)
    if kind != "colour":
        img.colorspace_settings.name = "Non-Color"
    node = nodes.new("ShaderNodeTexImage"); node.image = img; node.name = kind
    images[kind] = img


def bake(kind: str, **kw) -> None:
    for n in nodes:
        n.select = False
    nodes[kind].select = True; nodes.active = nodes[kind]
    only(low, also=high)
    bpy.ops.object.bake(**kw)
    images[kind].filepath_raw = str(OUT / f"suit_{kind}.png"); images[kind].file_format = "PNG"; images[kind].save()


def emit(socket_name: str) -> None:
    """Rewire each of the source's materials to glow with what feeds one input, so it bakes without lighting."""
    for m in high.data.materials:
        nt = m.node_tree
        p = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
        sock = p.inputs[socket_name]
        e = nt.nodes.new("ShaderNodeEmission")
        if sock.is_linked:
            nt.links.new(sock.links[0].from_socket, e.inputs["Color"])
        else:
            v = sock.default_value
            e.inputs["Color"].default_value = (v, v, v, 1.0) if isinstance(v, float) else tuple(v)
        nt.links.new(e.outputs[0], out.inputs["Surface"])


bake("normal", type="NORMAL")
bake("roughness", type="ROUGHNESS")
emit("Metallic"); bake("metallic", type="EMIT")
emit("Base Color"); bake("colour", type="EMIT")
for kind in images:                                              # use the saved files from here on: a baked image loses its pixels once saved
    fresh = bpy.data.images.load(str(OUT / f"suit_{kind}.png"))
    fresh.colorspace_settings.name = "sRGB" if kind == "colour" else "Non-Color"
    nodes[kind].image = fresh; fresh.pack()
links.new(nodes["colour"].outputs["Color"], shader.inputs["Base Color"])
links.new(nodes["roughness"].outputs["Color"], shader.inputs["Roughness"])
links.new(nodes["metallic"].outputs["Color"], shader.inputs["Metallic"])
nm = nodes.new("ShaderNodeNormalMap"); links.new(nodes["normal"].outputs["Color"], nm.inputs["Color"]); links.new(nm.outputs[0], shader.inputs["Normal"])
high.hide_render = True; high.hide_set(True)

# The skeleton.
arm_data = bpy.data.armatures.new("CrewSkeleton"); arm = bpy.data.objects.new("CrewSkeleton", arm_data); scene.collection.objects.link(arm)
only(arm); bpy.ops.object.mode_set(mode="EDIT")
for bn in bones:
    eb = arm_data.edit_bones.new(bn["name"]); eb.head = Vector(to_blender(bn["head"])); eb.tail = Vector(to_blender(bn["tail"]))
    if bn["parent"]:
        eb.parent = arm_data.edit_bones[bn["parent"]]
bpy.ops.object.mode_set(mode="OBJECT")


w = np.zeros((len(vc), len(bone_names))); w[np.arange(len(vc)), owner] = 1.0
for i, (j, share) in mix.items():
    w[i, owner[i]] = 1.0 - share; w[i, j] = share
edges = np.array([e.vertices[:] for e in low.data.edges])
deg = np.bincount(edges.ravel(), minlength=len(vc)).astype(float)[:, None]
for _ in range(int(rig.get("blend_rounds", 4))):               # soften the boundaries, so a joint bends over a few centimetres
    acc = np.zeros_like(w); np.add.at(acc, edges[:, 0], w[edges[:, 1]]); np.add.at(acc, edges[:, 1], w[edges[:, 0]])
    w = 0.5 * w + 0.5 * acc / np.maximum(deg, 1)
keep = np.argsort(-w, axis=1)[:, :4]
groups = [low.vertex_groups.new(name=n) for n in bone_names]
for i in range(len(vc)):
    ws = w[i, keep[i]]; ws = np.where(ws < 0.02, 0, ws); ws /= ws.sum()
    for j, x in zip(keep[i], ws):
        if x > 0:
            groups[j].add([i], float(x), "REPLACE")
low.parent = arm
low.modifiers.new("Skeleton", "ARMATURE").object = arm
bpy.ops.wm.save_as_mainfile(filepath=str(OUT / "suit.blend"))
only(low, also=arm)
bpy.ops.export_scene.gltf(filepath=str(OUT / "suit_rigged.glb"), use_selection=True, export_yup=True, export_image_format="AUTO")

# 6. Stress poses, rendered.
scene.cycles.samples = 24; scene.cycles.use_denoising = False
scene.render.resolution_x, scene.render.resolution_y = 700, 1000
world = bpy.data.worlds.new("W"); scene.world = world; world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.35, 0.37, 0.40, 1); world.node_tree.nodes["Background"].inputs[1].default_value = 1.0
sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN")); sun.data.energy = 3.0; sun.rotation_euler = (math.radians(50), 0, math.radians(30)); scene.collection.objects.link(sun)
cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam")); scene.collection.objects.link(cam); scene.camera = cam; cam.data.lens = 60


def look(yaw_deg: float, dist: float = 5.2, at=(0, 0, 0.95)) -> None:
    a = math.radians(yaw_deg)
    cam.location = Vector(at) + Vector((dist * math.sin(a), -dist * math.cos(a), 0.5))
    cam.rotation_euler = (Vector(at) - cam.location).to_track_quat("-Z", "Y").to_euler()


def turn(bone: str, axis: str, deg: float) -> None:
    """Rotate a bone about a world axis through its head (Blender axes: X right, -Y front, Z up)."""
    pb = arm.pose.bones[bone]
    head = arm.matrix_world @ pb.head
    pb.matrix = Matrix.Translation(head) @ Matrix.Rotation(math.radians(deg), 4, axis) @ Matrix.Translation(-head) @ pb.matrix
    bpy.context.view_layer.update()


POSES = {
    "rest": [],
    "arms_up": [("upper_arm_R", "Y", -110), ("upper_arm_L", "Y", 110)],
    "arms_out": [("upper_arm_R", "Y", -70), ("upper_arm_L", "Y", 70), ("forearm_R", "X", -60), ("forearm_L", "X", -60)],
    "reach": [("upper_arm_R", "X", -85), ("upper_arm_L", "X", -85), ("forearm_R", "X", -25), ("forearm_L", "X", -25)],
    "crouch": [("spine", "X", -25), ("thigh_R", "X", -95), ("thigh_L", "X", -95), ("shin_R", "X", 125), ("shin_L", "X", 125), ("foot_R", "X", -30), ("foot_L", "X", -30)],
    "stride": [("thigh_R", "X", -45), ("shin_R", "X", 40), ("thigh_L", "X", 30), ("shin_L", "X", 25), ("upper_arm_L", "X", -35), ("upper_arm_R", "X", 30), ("head", "Z", 40)],
}
for name, moves in {**POSES, **{k: [tuple(m) for m in v] for k, v in rig.get("poses", {}).items()}}.items():
    arm.location.z = 0.0                                       # turn() works with the skeleton standing at the origin
    for pb in arm.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    bpy.context.view_layer.update()
    for bone, axis, deg in moves:
        turn(bone, axis, deg)
    arm.location.z = 0.0; bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get(); dg.update()
    posed = low.evaluated_get(dg)
    arm.location.z = -min((posed.matrix_world @ v.co).z for v in posed.data.vertices)   # stand the pose on the floor
    bpy.context.view_layer.update()
    for view, yaw in (("front", 30), ("back", 150)):
        look(yaw)
        scene.render.filepath = str(OUT / f"pose_{name}_{view}.png")
        bpy.ops.render.render(write_still=True)
print("DONE")
