"""Decimate a high-poly mesh into variants and bake its wear maps onto each (Blender, headless).

    blender -b --factory-startup -P tools/lookdev/bake_wear_maps.py -- <hi.glb> <out_dir> [--keep 0.9,0.75,0.5,0.2,0.05,0.01] [--size 1024]

For each keep ratio (the share of triangles kept; 0.9 is a 10 % reduction), this:
1. copies the high-poly mesh and applies a Decimate (collapse) modifier at that ratio;
2. unwraps the copy with Smart UV Project (the standard route: the maps are UV textures);
3. bakes from the high-poly onto the copy (selected to active, Cycles on the CPU):
   - `_normal.png`: tangent-space normal map, so the low copy keeps the fillets' shading;
   - `_ao.png`: ambient occlusion (dark in crevices);
   - `_edges.png`: a convex-edge mask on the high-poly, per pixel: a Bevel node finds every edge, and a short-range
     AO drops the concave creases (0 on open faces and in creases, 1 on outside edges and corners). Cycles' Pointiness was tried first: it is stored per vertex,
     so on faces whose only vertices sit at the fillets it spreads across the whole face;
4. exports the copy as `<name>_k<ratio>.glb` with UVs, normals and tangents; materials keep their role names (and
   are exported, so a later `--low` run on the same file still has slots to bake into).

A `variants.json` beside them lists each variant's triangle count and files.

With `--low <glb>` it bakes onto that mesh instead (no decimation): maps go to `maps/<stem>_<map>.png` beside it with
their import settings frozen (normal map as a normal map, masks as lossless data), and the mesh is written back with
its UVs. The map size follows the texel-density rule: about 1024 px per metre of the longest side, a power of two from
256 to 2048 (`--density`, or a fixed `--size`). Deterministic for the same inputs and
Blender build apart from Cycles' sampling noise in the AO map.
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bpy


def args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("hi")
    ap.add_argument("out")
    ap.add_argument("--keep", default="0.9,0.75,0.5,0.2,0.05,0.01")
    ap.add_argument("--low", default="", help="bake onto this mesh (a GLB) instead of decimating; its file name's last "
                                              "_<tag> names the variant (for example _t20k)")
    ap.add_argument("--smooth-angle", type=float, default=60.0, help="with --low: auto-smooth angle, degrees")
    ap.add_argument("--size", type=int, default=0, help="map size in pixels; 0 picks it by texel density")
    ap.add_argument("--density", type=float, default=1024.0, help="with --size 0: pixels per metre of the model's longest side")
    ap.add_argument("--maps-dir", default="maps", help="with --low: folder for the maps, relative to the output folder")
    ap.add_argument("--samples", type=int, default=32, help="AO samples")
    ap.add_argument("--edge-radius", type=float, default=0.010, help="Bevel radius for the edge mask, metres")
    ap.add_argument("--edge-gain", type=float, default=12.0, help="edge mask contrast")
    ap.add_argument("--crease-cut", type=float, default=4.0,
                    help="power on the short-range AO in the edge mask: higher drops concave creases more firmly")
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


def _res_path(p: Path) -> str:
    root = p.resolve().parent
    while not (root / "project.godot").is_file():
        if root.parent == root:
            raise SystemExit(f"{p} is not inside a Godot project")
        root = root.parent
    return "res://" + p.resolve().relative_to(root).as_posix()


def write_import(png: Path, normal: bool) -> None:
    """Freeze how Godot imports a baked map: a normal map as a normal map; a mask as plain lossless data, so it is
    never colour-corrected or lossy-compressed. Written only if Godot has not made one yet."""
    imp = Path(str(png) + ".import")
    if imp.exists():
        return
    params = ("compress/mode=2\ncompress/normal_map=1\n" if normal else "compress/mode=0\ncompress/normal_map=2\n")
    imp.write_text('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[deps]\n\n'
                   f'source_file="{_res_path(png)}"\n\n[params]\n\n{params}mipmaps/generate=true\n')


def main():
    a = args()
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = a.samples
    sc.render.bake.margin = 8

    bpy.ops.import_scene.gltf(filepath=a.hi)
    hi = [o for o in bpy.context.scene.objects if o.type == "MESH"][0]
    # cadkit writes each triangle corner separately; weld them so Pointiness and the decimator see connected surfaces.
    select_only(hi)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=1e-5)
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.shade_smooth()
    base = Path(a.hi).stem.removesuffix("_hi")
    n_hi = tri_count(hi)
    print(f"[bake] {base}: high-poly {n_hi} triangles")
    rows = []
    jobs = [(float(k), f"k{float(k):g}".replace(".", "p")) for k in a.keep.split(",")] if not a.low else \
        [(None, Path(a.low).stem)]
    if not a.size:
        a.size = map_size(max(hi.dimensions), a.density)
        print(f"[bake] map size {a.size} px ({a.density:g} px/m over {max(hi.dimensions):.2f} m)")
    for keep, tag in jobs:
        if a.low:
            bpy.ops.import_scene.gltf(filepath=a.low)
            lo = [o for o in bpy.context.selected_objects if o.type == "MESH"][0]
            lo.name = tag
            select_only(lo)
            bpy.ops.object.mode_set(mode="EDIT")
            bpy.ops.mesh.select_all(action="SELECT")
            bpy.ops.mesh.remove_doubles(threshold=1e-5)
            bpy.ops.object.mode_set(mode="OBJECT")
            bpy.ops.object.shade_smooth_by_angle(angle=math.radians(a.smooth_angle))
        else:
            lo = hi.copy(); lo.data = hi.data.copy(); lo.name = f"{base}_{tag}"
            bpy.context.collection.objects.link(lo)
            lo.data.materials.clear()
            for s in hi.material_slots:
                lo.data.materials.append(s.material.copy())
        select_only(lo)
        if keep is not None and keep < 1.0:
            mod = lo.modifiers.new("Decimate", "DECIMATE")
            mod.decimate_type = "COLLAPSE"; mod.ratio = keep; mod.use_collapse_triangulate = True
            bpy.ops.object.modifier_apply(modifier=mod.name)
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.003)
        bpy.ops.object.mode_set(mode="OBJECT")
        files = {}
        # Cage distance: the decimated surface may sit a little off the high-poly; scale with the reduction.
        sc.render.bake.use_selected_to_active = True
        sc.render.bake.cage_extrusion = 0.002 if keep is not None and keep >= 0.2 else 0.006
        sc.render.bake.max_ray_distance = 0.02
        for kind, data in (("normal", True), ("ao", True), ("edges", True)):
            img = image(f"{lo.name}_{kind}", a.size, data)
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
            mdir = out / a.maps_dir if a.low else out
            mdir.mkdir(parents=True, exist_ok=True)
            p = mdir / f"{lo.name}_{kind}.png"
            img.filepath_raw = str(p); img.file_format = "PNG"; img.save()
            write_import(p, normal=(kind == "normal"))
            files[kind] = str(p.relative_to(out))
            print(f"[bake]   {lo.name} {kind}")
        for slot in lo.material_slots:
            nt = slot.material.node_tree
            for n in [n for n in nt.nodes if n.name == "BAKE_TARGET"]:
                nt.nodes.remove(n)
        select_only(lo)
        glb = out / f"{lo.name}.glb"
        bpy.ops.export_scene.gltf(filepath=str(glb), use_selection=True, export_format="GLB", export_texcoords=True,
                                  export_normals=True, export_tangents=True, export_materials="EXPORT",
                                  export_yup=True, export_apply=True)
        files["glb"] = glb.name
        rows.append({"keep": keep, "tag": tag, "triangles": tri_count(lo), "files": files})
        print(f"[bake] {lo.name}: {rows[-1]['triangles']} triangles")
        bpy.data.objects.remove(lo, do_unlink=True)
    if a.low:
        return
    # Merge with an earlier run's list: a variant baked again replaces its old row, by tag.
    jf = out / f"{base}_variants.json"
    old = json.loads(jf.read_text()).get("variants", []) if jf.is_file() else []
    tags = {r["tag"] for r in rows}
    def tag_of(r: dict) -> str:
        return r["tag"] if r.get("tag") else f"k{r['keep']:g}".replace(".", "p")
    keep_old = [r for r in old if tag_of(r) not in tags]
    merged = sorted(keep_old + [dict(r, tag=tag_of(r)) for r in rows], key=lambda r: -r["triangles"])
    jf.write_text(json.dumps({"source": Path(a.hi).name, "high_poly_triangles": n_hi, "map_size": a.size,
                              "variants": merged}, indent=2))


main()
