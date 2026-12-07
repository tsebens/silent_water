"""Blender side of bake_parts.py (run by it, never imported): unwrap each scripted part and bake its maps (#2262).

    blender -b --factory-startup -P bake_parts_bpy.py -- <source.glb> <model_dir> <out_dir> [--density 256] [--only part ...]

<source.glb> is the image-to-3D mesh in the sub frame, made symmetric (bake_parts.py writes it). <model_dir> is
build_model.py's output. For each part (its solids stay separate objects but share one UV layout and one set of maps):

- `<part>_basecolor.png`: the source's texture, carried across (selected to active, the source shown as pure emission);
- `<part>_normal.png`: tangent normals from the source, so its surface detail shades the plain scripted faces;
- `<part>_ao.png`: ambient occlusion of the scripted model itself, all parts in place (port copies included);
- `<part>_edges.png`: the convex-edge mask of the scripted part, by cadkit's recipe (Bevel node times short-range
  AO): 0 on open faces and in creases, 1 on outside edges and corners. For wear. Unlike cadkit's, which is a hard
  1 cm line, this one is wide and soft (EDGE_RADIUS_M, EDGE_GAIN): it falls away over about 5 cm, so a shader can
  choose how far from the edge the wear reaches, and vary it.

`--kinds solid` writes one more, `<part>_solid.png` with `<part>_solids.json`: which solid each pixel belongs to
(grey level 20 x the solid's place in the JSON list, counting from 1), so a later step can treat solids differently.

Occlusion and edges come from the scripted geometry, not the source: its edges are clean, the source's are lumpy.
Map size follows the part's surface area at `density` pixels per metre, a power of two from 256 to 2048.
Writes the maps, `<part>.glb` (UVs, tangents, base colour and normal map wired in), `model_baked.glb` (every part,
port copies included) and `bake.json`.
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np

CAGE_M = 0.10                       # rays start this far outside the scripted surface...
REACH_M = 0.50                      # ...and look this far in for the source
EDGE_RADIUS_M = 0.05
EDGE_GAIN = 3.5                     # 1 - cos(45 deg) is 0.29: a square edge just reaches 1 at its crest
POSITION_SPAN_M = 16.0              # the position map covers a cube this wide about the origin
AO_DISTANCE_M = 1.0


def args():
    argv = sys.argv[sys.argv.index("--") + 1:]
    ap = argparse.ArgumentParser()
    ap.add_argument("source"); ap.add_argument("model"); ap.add_argument("out")
    ap.add_argument("--density", type=float, default=256.0); ap.add_argument("--only", nargs="*", default=None)
    ap.add_argument("--ao-samples", type=int, default=64)
    ap.add_argument("--kinds", nargs="*", default=None, help="re-bake only these maps (normal, ao, edges); nothing else is rewritten")
    return ap.parse_args(argv)


def select_only(*obs, active=None):
    bpy.ops.object.select_all(action="DESELECT")
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = active or obs[-1]


def import_glb(path) -> list:
    bpy.ops.import_scene.gltf(filepath=str(path))
    return [o for o in bpy.context.selected_objects if o.type == "MESH"]


def emission_of_base_colour(mat):
    """Rewire a material to emit its base colour texture, so a bake of it carries no lighting."""
    nt = mat.node_tree
    tex = next(n for n in nt.nodes if n.type == "TEX_IMAGE" and any(l.to_socket.name == "Base Color" for l in n.outputs["Color"].links))
    em = nt.nodes.new("ShaderNodeEmission")
    out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
    nt.links.new(tex.outputs["Color"], em.inputs["Color"])
    nt.links.new(em.outputs[0], out.inputs["Surface"])


def edge_material(radius: float, gain: float = EDGE_GAIN, ao_power: float = 4.0):
    """cadkit's convex-edge mask (tools/cadkit/cadkit/blender_bake_bpy.py, `emit_edges`), as a material."""
    m = bpy.data.materials.new("EDGES"); m.use_nodes = True
    nt = m.node_tree; nt.nodes.clear()
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    bev = nt.nodes.new("ShaderNodeBevel"); bev.samples = 16; bev.inputs["Radius"].default_value = radius
    dot = nt.nodes.new("ShaderNodeVectorMath"); dot.operation = "DOT_PRODUCT"
    inv = nt.nodes.new("ShaderNodeMath"); inv.operation = "SUBTRACT"; inv.inputs[0].default_value = 1.0
    mul = nt.nodes.new("ShaderNodeMath"); mul.operation = "MULTIPLY"; mul.inputs[1].default_value = gain; mul.use_clamp = True
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion"); ao.samples = 16; ao.only_local = True; ao.inputs["Distance"].default_value = radius * 1.5
    pw = nt.nodes.new("ShaderNodeMath"); pw.operation = "POWER"; pw.inputs[1].default_value = ao_power
    conv = nt.nodes.new("ShaderNodeMath"); conv.operation = "MULTIPLY"
    em = nt.nodes.new("ShaderNodeEmission"); out = nt.nodes.new("ShaderNodeOutputMaterial")
    for a, b in [(ao.outputs["AO"], pw.inputs[0]), (geo.outputs["Normal"], dot.inputs[0]), (bev.outputs["Normal"], dot.inputs[1]),
                 (dot.outputs["Value"], inv.inputs[1]), (inv.outputs[0], mul.inputs[0]), (mul.outputs[0], conv.inputs[0]),
                 (pw.outputs[0], conv.inputs[1]), (conv.outputs[0], em.inputs["Color"]), (em.outputs[0], out.inputs["Surface"])]:
        nt.links.new(a, b)
    return m


def white_material():
    m = bpy.data.materials.new("WHITE"); m.use_nodes = True
    nt = m.node_tree; nt.nodes.clear()
    em = nt.nodes.new("ShaderNodeEmission"); out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(em.outputs[0], out.inputs["Surface"])
    return m


def position_material():
    """Emits where the surface is, in Blender's world frame, squeezed into 0..1 (POSITION_SPAN_M across, centred)."""
    m = bpy.data.materials.new("POSITION"); m.use_nodes = True
    nt = m.node_tree; nt.nodes.clear()
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    mul = nt.nodes.new("ShaderNodeVectorMath"); mul.operation = "SCALE"; mul.inputs["Scale"].default_value = 1.0 / POSITION_SPAN_M
    add = nt.nodes.new("ShaderNodeVectorMath"); add.operation = "ADD"; add.inputs[1].default_value = (0.5, 0.5, 0.5)
    em = nt.nodes.new("ShaderNodeEmission"); out = nt.nodes.new("ShaderNodeOutputMaterial")
    for a, b in [(geo.outputs["Position"], mul.inputs[0]), (mul.outputs["Vector"], add.inputs[0]), (add.outputs["Vector"], em.inputs["Color"]),
                 (em.outputs[0], out.inputs["Surface"])]:
        nt.links.new(a, b)
    return m


def target(mat, img):
    nt = mat.node_tree
    n = nt.nodes.get("BAKE_TARGET") or nt.nodes.new("ShaderNodeTexImage")
    n.name = "BAKE_TARGET"; n.image = img; nt.nodes.active = n


def map_size(area_m2: float, density: float) -> int:
    want = math.sqrt(area_m2 / 0.55) * density                     # a Smart UV layout fills a little over half the square
    return int(min(2048, max(256, 2 ** math.ceil(math.log2(max(want, 1.0))))))


def main():
    a = args()
    model, out = Path(a.model), Path(a.out); out.mkdir(parents=True, exist_ok=True)
    manifest = json.loads((model / "model.json").read_text())["parts"]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.seed = 0
    sc.world = bpy.data.worlds.new("W"); sc.world.light_settings.distance = AO_DISTANCE_M
    bake = sc.render.bake
    bake.margin = 12; bake.cage_extrusion = CAGE_M; bake.max_ray_distance = REACH_M; bake.normal_space = "TANGENT"

    src_parts = import_glb(a.source)
    select_only(*src_parts, active=src_parts[0]); bpy.ops.object.join()
    src = bpy.context.view_layer.objects.active; src.name = "SOURCE"
    bpy.ops.object.shade_smooth()
    src_mats = [s.material for s in src.material_slots]
    src_emit = []
    for m in src_mats:
        e = m.copy(); emission_of_base_colour(e); src_emit.append(e)
    edges, white, position = edge_material(EDGE_RADIUS_M), white_material(), position_material()

    parts = {}
    for entry in manifest:
        obs = import_glb(model / "parts" / f"{entry['part']}.glb")
        mat = bpy.data.materials.new(entry["part"]); mat.use_nodes = True
        for o in obs:
            o.name = f"{entry['part']}/{o.name.split('.')[0]}"
            o.data.materials.clear(); o.data.materials.append(mat)
        select_only(*obs, active=obs[0])
        bpy.ops.object.mode_set(mode="EDIT")                       # all the part's solids at once, so they share one layout
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.mesh.remove_doubles(threshold=1e-5)
        bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.004)
        bpy.ops.uv.select_all(action="SELECT")
        bpy.ops.uv.pack_islands(margin=0.004, rotate=True)         # Smart UV lays each solid out alone; this packs them into one square
        bpy.ops.object.mode_set(mode="OBJECT")
        bpy.ops.object.shade_smooth_by_angle(angle=math.radians(40.0))
        twins = []
        if entry["mirror"]:
            for o in obs:
                t = o.copy(); t.data = o.data.copy(); t.name = o.name + "_port"; sc.collection.objects.link(t)
                t.scale.x = -1
                select_only(t); bpy.ops.object.transform_apply(scale=True)
                bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.mesh.flip_normals(); bpy.ops.object.mode_set(mode="OBJECT")
                twins.append(t)
        area = sum(p.area for o in obs for p in o.data.polygons)
        parts[entry["part"]] = {"obs": obs, "twins": twins, "mat": mat, "area": area, "size": map_size(area, a.density)}

    report = []
    for name, p in parts.items():
        if a.only and name not in a.only:
            continue
        size, mat, obs = p["size"], p["mat"], p["obs"]
        maps = {}
        for kind in a.kinds or ("mask", "hit", "basecolor", "normal", "ao", "edges"):
            img = bpy.data.images.new(f"{name}_{kind}", size, size, alpha=True, float_buffer=kind == "position")
            img.generated_color = (0, 0, 0, 0)
            img.colorspace_settings.name = "sRGB" if kind == "basecolor" else "Non-Color"
            target({"mask": white, "edges": edges, "position": position}.get(kind, mat), img)
            if kind == "solid":
                (out / f"{name}_solids.json").write_text(json.dumps([o.name.split("/")[-1] for o in obs]) + "\n")
            from_source = kind in ("hit", "basecolor", "normal")
            src.hide_render = not from_source
            bake.use_selected_to_active = from_source
            bake.margin = 0 if kind in ("mask", "hit") else 12
            sc.cycles.samples = a.ao_samples if kind == "ao" else 16 if kind == "edges" else 1
            for s, m, e in zip(src.material_slots, src_mats, src_emit):
                s.material = e if kind == "basecolor" else white if kind == "hit" else m
            for i, o in enumerate(obs):
                bake.use_clear = i == 0
                if kind in ("mask", "edges", "position"):
                    o.data.materials[0] = {"mask": white, "edges": edges, "position": position}[kind]
                if kind == "solid":
                    tag = white.copy(); level = (i + 1) * 20 / 255.0
                    tag.node_tree.nodes["Emission"].inputs["Color"].default_value = (level, level, level, 1.0)
                    target(tag, img); o.data.materials[0] = tag
                select_only(src, o, active=o) if from_source else select_only(o)
                bpy.ops.object.bake(type={"normal": "NORMAL", "ao": "AO"}.get(kind, "EMIT"))
                o.data.materials[0] = mat
            maps[kind] = img
            if kind == "position":         # as numbers, in the model's own frame (glTF: Y up), rows from the top like the PNGs
                px = np.array(img.pixels[:], dtype=np.float32).reshape(size, size, 4)[::-1]
                b = (px[:, :, :3] - 0.5) * POSITION_SPAN_M
                np.savez_compressed(out / f"{name}_position.npz", position=np.dstack([b[:, :, 0], b[:, :, 2], -b[:, :, 1]]).astype(np.float32))
            elif kind not in ("mask", "hit"):
                img.filepath_raw = str(out / f"{name}_{kind}.png"); img.file_format = "PNG"; img.save()
            print(f"[bake] {name} {kind} {size}px", flush=True)
        if a.kinds:
            continue
        px = lambda im: np.array(im.pixels[:], dtype=np.float32).reshape(size, size, 4)
        inside = px(maps["mask"])[:, :, 0] > 0.5                    # pixels the layout uses
        missed = inside & (px(maps["hit"])[:, :, 0] < 0.5)          # of those, where no source surface was found
        report.append({"part": name, "size_px": size, "area_m2": round(p["area"], 2), "px_per_m": round(math.sqrt(inside.sum() / max(p["area"], 1e-9))),
                       "layout_fill": round(float(inside.mean()), 2), "source_not_found": round(float(missed.sum() / max(inside.sum(), 1)), 3)})
        # The part's finished material: base colour and normal map.
        nt = mat.node_tree
        nt.nodes.remove(nt.nodes["BAKE_TARGET"])
        bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        col = nt.nodes.new("ShaderNodeTexImage"); col.image = maps["basecolor"]
        nrm = nt.nodes.new("ShaderNodeTexImage"); nrm.image = maps["normal"]
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(col.outputs["Color"], bsdf.inputs["Base Color"]); nt.links.new(nrm.outputs["Color"], nmap.inputs["Color"]); nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
        bsdf.inputs["Roughness"].default_value = 0.6
        bpy.data.images.remove(maps["mask"]); bpy.data.images.remove(maps["hit"])
        select_only(*obs)
        bpy.ops.export_scene.gltf(filepath=str(out / f"{name}.glb"), use_selection=True, export_format="GLB", export_tangents=True, export_yup=True, export_apply=True)

    if a.kinds:
        return
    (out / "bake.json").write_text(json.dumps(report, indent=1) + "\n")
    if not a.only:
        everything = [o for p in parts.values() for o in p["obs"] + p["twins"]]
        select_only(*everything)
        bpy.ops.export_scene.gltf(filepath=str(out / "model_baked.glb"), use_selection=True, export_format="GLB", export_tangents=True, export_yup=True, export_apply=True)
    print(json.dumps(report, indent=1))


main()
