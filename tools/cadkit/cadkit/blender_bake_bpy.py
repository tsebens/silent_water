"""Blender side of the cadkit bake (run by `cadkit.blender_bake`, never imported): bake a game mesh's maps from the
filleted high-poly, headless.

    blender -b --factory-startup -P blender_bake_bpy.py -- <hi.glb> <out_dir> --low <game.glb> [--size 0] ...

Generalised from the look-dev experiment's `bake_wear_maps.py` (`--low` mode only; the decimating mode is gone, because
cadkit tessellates the game mesh from the CAD shapes). It:
1. unwraps the game mesh with Smart UV Project;
2. bakes from the high-poly onto it (selected to active, Cycles on the CPU):
   - `<stem>_normal.png`: tangent-space normal map, so the game mesh keeps the fillets' shading;
   - `<stem>_ao.png`: ambient occlusion (dark in crevices);
   - `<stem>_edges.png`: the convex-edge mask: a Bevel node finds every edge and a short-range AO drops the concave
     creases (0 on open faces and in creases, 1 on outside edges and corners);
3. writes the maps and the game GLB back with its UVs and tangents.
The map size follows the texel-density rule: about 1024 px per metre of the longest side, a power of two from 256 to 2048.
"""
import argparse
import math
import re
import sys
from pathlib import Path

import bpy


def args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("hi")
    ap.add_argument("out")
    ap.add_argument("--low", required=True, help="the game mesh (a GLB); its stem names the maps")
    ap.add_argument("--smooth-angle", type=float, default=60.0, help="auto-smooth angle, degrees")
    ap.add_argument("--size", type=int, default=0, help="map size in pixels; 0 picks it by texel density")
    ap.add_argument("--density", type=float, default=1024.0, help="with --size 0: pixels per metre of the longest side")
    ap.add_argument("--samples", type=int, default=32, help="AO samples")
    ap.add_argument("--edge-radius", type=float, default=0.010, help="Bevel radius for the edge mask, metres")
    ap.add_argument("--edge-gain", type=float, default=12.0, help="edge mask contrast")
    ap.add_argument("--crease-cut", type=float, default=4.0,
                    help="power on the short-range AO in the edge mask: higher drops concave creases more firmly")
    ap.add_argument("--cage", type=float, default=0.002, help="cage extrusion, metres")
    ap.add_argument("--ray", type=float, default=0.02, help="longest bake ray, metres")
    ap.add_argument("--hi-smooth-angle", type=float, default=180.0,
                    help="smooth the high-poly only across edges flatter than this, degrees (180: all, for filleted CAD)")
    ap.add_argument("--keep-colors", action="store_true", help="write the game mesh's vertex colours back to its GLB")
    return ap.parse_args(argv)


def tri_count(ob) -> int:
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


def select_only(*obs, active=None):
    bpy.ops.object.select_all(action="DESELECT")
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = active or obs[-1]


def image(name: str, size: int, data: bool) -> bpy.types.Image:
    img = bpy.data.images.new(name, size, size, alpha=False, float_buffer=False)
    img.colorspace_settings.name = "Non-Color" if data else "sRGB"
    return img


def bake_target(ob, img):
    """Give every material slot of `ob` an active image node pointing at `img` (Cycles bakes into the active node).
    A mesh with no material gets one, so there is always a slot to bake into."""
    if not ob.material_slots:
        ob.data.materials.append(bpy.data.materials.new(f"{ob.name}_bake"))
    for slot in ob.material_slots:
        m = slot.material
        m.use_nodes = True
        nt = m.node_tree
        for n in [n for n in nt.nodes if n.name == "BAKE_TARGET"]:
            nt.nodes.remove(n)
        n = nt.nodes.new("ShaderNodeTexImage")
        n.name = "BAKE_TARGET"
        n.image = img
        nt.nodes.active = n


def emit_edges(ob, radius_m: float, gain: float, ao_power: float):
    """Replace the high-poly's materials with an emission of its convex-edge mask, per bake pixel (Cycles):
    - how far a Bevel node's rounded normal turns from the true normal: high on every edge, convex or concave;
    - times a short-range ambient occlusion (AO node, local only, distance a few bevel radii), raised to `ao_power`:
      open on a convex edge or corner, dark in a crease, so creases drop out.
    The product is the standard Blender edge-wear mask: 0 on open faces and in creases, 1 on outside edges and corners."""
    m = bpy.data.materials.new("EDGES")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    bev = nt.nodes.new("ShaderNodeBevel"); bev.samples = 16; bev.inputs["Radius"].default_value = radius_m
    dot = nt.nodes.new("ShaderNodeVectorMath"); dot.operation = "DOT_PRODUCT"
    inv = nt.nodes.new("ShaderNodeMath"); inv.operation = "SUBTRACT"; inv.inputs[0].default_value = 1.0
    mul = nt.nodes.new("ShaderNodeMath"); mul.operation = "MULTIPLY"; mul.inputs[1].default_value = gain; mul.use_clamp = True
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion"); ao.samples = 16; ao.only_local = True
    ao.inputs["Distance"].default_value = radius_m * 3.0
    pw = nt.nodes.new("ShaderNodeMath"); pw.operation = "POWER"; pw.inputs[1].default_value = ao_power
    conv = nt.nodes.new("ShaderNodeMath"); conv.operation = "MULTIPLY"
    em = nt.nodes.new("ShaderNodeEmission")
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(ao.outputs["AO"], pw.inputs[0])
    nt.links.new(geo.outputs["Normal"], dot.inputs[0])
    nt.links.new(bev.outputs["Normal"], dot.inputs[1])
    nt.links.new(dot.outputs["Value"], inv.inputs[1])
    nt.links.new(inv.outputs[0], mul.inputs[0])
    nt.links.new(mul.outputs[0], conv.inputs[0])
    nt.links.new(pw.outputs[0], conv.inputs[1])
    nt.links.new(conv.outputs[0], em.inputs["Color"])
    nt.links.new(em.outputs[0], out.inputs["Surface"])
    saved = [s.material for s in ob.material_slots]
    for s in ob.material_slots:
        s.material = m
    return saved


def map_size(longest_m: float, density: float) -> int:
    """Texel-density rule: about `density` pixels per metre of the model's longest side, as a power of two from 256
    to 2048."""
    want = max(longest_m * density, 1.0)
    return int(min(2048, max(256, 2 ** math.ceil(math.log2(want)))))


def main():
    a = args()
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = a.samples
    sc.cycles.seed = 0
    sc.render.bake.margin = 8

    bpy.ops.import_scene.gltf(filepath=a.hi)
    hi = [o for o in bpy.context.scene.objects if o.type == "MESH"][0]
    for m in hi.data.materials:         # so the part's own materials, imported next, keep the role name (no ".001")
        m.name = "HI_" + m.name
    select_only(hi)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=1e-5)
    bpy.ops.object.mode_set(mode="OBJECT")
    if a.hi_smooth_angle >= 180.0:
        bpy.ops.object.shade_smooth()
    else:
        bpy.ops.object.shade_smooth_by_angle(angle=math.radians(a.hi_smooth_angle))
    print(f"[bake] high-poly {tri_count(hi)} triangles")
    if not a.size:
        a.size = map_size(max(hi.dimensions), a.density)
        print(f"[bake] map size {a.size} px ({a.density:g} px/m over {max(hi.dimensions):.2f} m)")
    tag = Path(a.low).stem
    bpy.ops.import_scene.gltf(filepath=a.low)
    lo = [o for o in bpy.context.selected_objects if o.type == "MESH"][0]
    lo.name = tag
    select_only(lo)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=1e-5)
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.003)
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(a.smooth_angle))
    sc.render.bake.use_selected_to_active = True
    sc.render.bake.cage_extrusion = a.cage
    sc.render.bake.max_ray_distance = a.ray
    for kind in ("normal", "ao", "edges"):
        img = image(f"{tag}_{kind}", a.size, True)
        bake_target(lo, img)
        select_only(hi, lo, active=lo)
        if kind == "edges":
            saved = emit_edges(hi, a.edge_radius, a.edge_gain, a.crease_cut)
            bpy.ops.object.bake(type="EMIT")
            for s, m in zip(hi.material_slots, saved):
                s.material = m
        elif kind == "normal":
            sc.render.bake.normal_space = "TANGENT"
            bpy.ops.object.bake(type="NORMAL")
        else:
            bpy.ops.object.bake(type="AO")
        p = out / f"{tag}_{kind}.png"
        img.filepath_raw = str(p)
        img.file_format = "PNG"
        img.save()
        print(f"[bake]   {tag} {kind}")
    for slot in lo.material_slots:
        nt = slot.material.node_tree
        for n in [n for n in nt.nodes if n.name == "BAKE_TARGET"]:
            nt.nodes.remove(n)
    for slot in lo.material_slots:      # the high-poly was imported first, so Blender suffixed these ("hull_metal.001"); the role is the name
        slot.material.name = re.sub(r"\.\d{3}$", "", slot.material.name)
    select_only(lo)
    bpy.ops.export_scene.gltf(filepath=str(out / f"{tag}.glb"), use_selection=True, export_format="GLB",
                              export_texcoords=True, export_normals=True, export_tangents=True,
                              export_materials="EXPORT", export_yup=True, export_apply=True,
                              **({"export_vertex_color": "ACTIVE"} if a.keep_colors else {}))
    print(f"[bake] {tag}: {tri_count(lo)} triangles")


main()
