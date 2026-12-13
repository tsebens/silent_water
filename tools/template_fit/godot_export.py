# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow"]
# ///
"""Move the baked scripted model into the Godot project: mesh, wear maps, materials and a scene (#2262).

    uv run godot_export.py <work_dir> <asset_dir>

<work_dir> holds model/model.json (build_model.py), baked/ (bake_parts.py) and material_library/ (fetch_materials.py).
<asset_dir> is a folder in the project, e.g. assets/models/vehicles/scout_template. Writes there:

- `<name>.glb`: the whole model, port copies included, with UVs and tangents and no materials inside (Blender strips
  them from baked/model_baked.glb). Nodes are named `<part>__<Solid>`.
- `maps/<part>_wear.png`: R occlusion, G convex edges, both baked from the part's own geometry.
- `materials/<part>__<finish>.tres`: one material for each finish a part uses. A finish is a name from finishes.json
  beside this script: a coat or glass. A coat is a shared look, `assets/palette/looks/<look>.tres` (a colour over a
  library surface, in the edge-wear paint shader), and the part's material is a MaterialInstance of it that adds only
  the part's wear map, so every asset on that look changes together. A look that does not exist yet is written from
  finishes.json; an existing one is never touched (looks are tuned by hand). Each solid names its finish in its part
  script's MATERIALS; one that names nothing gets the default.
- `<name>.tscn`, which instances the GLB and gives every mesh its material.

Nothing here comes from the image-to-3D mesh: the model's look is the finishes its parts name, and nothing else.
The library surfaces the finishes use are copied to assets/palette/textures/<surface>/ if they are not there yet
(the palette's shared textures; `surface` is the material's project name in material_library.json).
"""
import argparse
import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

REPO = Path(__file__).resolve().parents[2]
SHADER = "res://assets/palette/shaders/edge_wear_paint.gdshader"
TEXTURES = REPO / "assets/palette/textures"
MAPS = {"albedo": "basecolor", "normal": "normal", "roughness": "roughness"}   # project name: library file
LOOKS = REPO / "assets/palette/looks"
INSTANCE = "res://src/palette/material_instance.gd"
GLASS_ROLE = "res://assets/palette/roles/glass.tres"
STRIP = '''
import bpy, sys
src, out = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
for o in bpy.context.scene.objects:
    if o.type == "MESH":
        o.name = o.name.replace("/", "__"); o.data.name = o.name
        for s in o.material_slots:
            s.material.node_tree.nodes.clear()
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_tangents=True, export_yup=True, export_apply=True, export_image_format="NONE")
print("NODES " + " ".join(sorted(o.name for o in bpy.context.scene.objects if o.type == "MESH")))
'''


def res(path: Path) -> str:
    return "res://" + path.resolve().relative_to(REPO).as_posix()


def colour(code: str) -> str:
    return "Color(%.4f, %.4f, %.4f, 1)" % tuple(int(code[i:i + 2], 16) / 255.0 for i in (1, 3, 5))


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("work"); ap.add_argument("asset")
    args = ap.parse_args()
    work, asset = Path(args.work), Path(args.asset).resolve()
    name = asset.name
    book = json.loads((Path(__file__).parent / "finishes.json").read_text())
    known, default = book["finishes"], book["default"]
    surface_of = {m["id"]: m["surface"] for m in json.loads((Path(__file__).parent / "material_library.json").read_text())["materials"] if "surface" in m}
    (asset / "maps").mkdir(parents=True, exist_ok=True); (asset / "materials").mkdir(exist_ok=True)

    # The mesh.
    with tempfile.NamedTemporaryFile("w", suffix=".py", delete=False) as f:
        f.write(STRIP)
    done = subprocess.run([os.environ.get("BLENDER_BIN", "blender"), "-b", "--factory-startup", "-P", f.name, "--",
                           str(work / "baked/model_baked.glb"), str(asset / f"{name}.glb")], capture_output=True, text=True)
    nodes = next((l.split()[1:] for l in done.stdout.splitlines() if l.startswith("NODES ")), None)
    if not nodes:
        raise SystemExit("Blender failed:\n" + (done.stdout + done.stderr)[-2000:])

    # Each solid's finish, by its part script's word.
    named = {f"{e['part']}__{solid}": finish for e in json.loads((work / "model/model.json").read_text())["parts"]
             for solid, finish in e.get("materials", {}).items()}
    finish_of = {n: named.get(n.removesuffix("_port"), default) for n in nodes}
    unknown = sorted({f for f in finish_of.values() if f not in known})
    if unknown:
        raise SystemExit(f"finishes.json has no finish called {unknown}")

    # The library surfaces in use, and the mean brightness of each (the shader reads the base colour as linear light).
    means = {}
    for mid in {book["worn_surface"]} | {known[f]["surface"] for f in finish_of.values() if "surface" in known[f]}:
        if mid not in surface_of:
            raise SystemExit(f"material_library.json gives {mid} no `surface` (its folder name in assets/palette/textures)")
        dst = TEXTURES / surface_of[mid]; dst.mkdir(parents=True, exist_ok=True)
        for f, to in [(f"{lib}.jpg", f"{surface_of[mid]}_{kind}.jpg") for kind, lib in MAPS.items()] + [("source.json", "source.json")]:
            if not (dst / to).exists():
                shutil.copy(work / "material_library" / mid / f, dst / to)
        lin = (np.asarray(Image.open(dst / f"{surface_of[mid]}_albedo.jpg").convert("RGB"), float) / 255.0) ** 2.2
        means[mid] = float((lin @ [0.2126, 0.7152, 0.0722]).mean())

    # The wear maps and the materials.
    for part in sorted({n.split("__")[0] for n in nodes}):
        ao = np.asarray(Image.open(work / f"baked/{part}_ao.png").convert("L"))
        edges = np.asarray(Image.open(work / f"baked/{part}_edges.png").convert("L"))
        Image.fromarray(np.dstack([ao, edges, np.zeros_like(ao)])).save(asset / "maps" / f"{part}_wear.png")
    material_of = {n: f"{n.split('__')[0]}__{finish_of[n]}" for n in nodes}
    for mat in sorted(set(material_of.values())):
        part, finish = mat.split("__"); spec = known[finish]
        if spec.get("glass"):
            continue                              # glass is the palette's role, not a file of this model's
        else:
            look = LOOKS / f"{spec['look']}.tres"
            if not look.exists():
                ext = [f'[ext_resource type="Shader" path="{SHADER}" id="1"]']
                body = [f"shader_parameter/coat_color = {colour(spec['colour'])}"]
                for use, mid in (("coat", spec["surface"]), ("worn", book["worn_surface"])):
                    for kind in ("albedo", "normal", "roughness"):
                        ext.append(f'[ext_resource type="Texture2D" path="{res(TEXTURES / surface_of[mid])}/{surface_of[mid]}_{kind}.jpg" id="{len(ext) + 1}"]')
                        body.append(f'shader_parameter/{use}_{kind} = ExtResource("{len(ext)}")')
                    body.append(f"shader_parameter/{use}_albedo_mean = {means[mid]:.4f}")
                look.write_text(f'[gd_resource type="ShaderMaterial" load_steps={len(ext) + 1} format=3]\n\n' + "\n".join(ext)
                                + f'\n\n[resource]\nresource_name = "{look.stem}"\nshader = ExtResource("1")\n' + "\n".join(body) + "\n")
            text = ('[gd_resource type="ShaderMaterial" script_class="MaterialInstance" load_steps=4 format=3]\n\n'
                    f'[ext_resource type="Texture2D" path="{res(asset / "maps" / (part + "_wear.png"))}" id="1"]\n'
                    f'[ext_resource type="Material" path="{res(look)}" id="2"]\n[ext_resource type="Script" path="{INSTANCE}" id="3"]\n\n'
                    f'[resource]\nresource_name = "{mat}"\nscript = ExtResource("3")\nparent = ExtResource("2")\n'
                    'overrides = {\n&"wear_map": ExtResource("1")\n}\n')
        (asset / "materials" / f"{mat}.tres").write_text(text)

    # The scene.
    used = sorted(set(material_of.values()))
    lines = [f'[gd_scene load_steps={len(used) + 2} format=3]', "", f'[ext_resource type="PackedScene" path="{res(asset / (name + ".glb"))}" id="model"]']
    paths = {m: GLASS_ROLE if known[m.split("__")[1]].get("glass") else res(asset / "materials" / (m + ".tres")) for m in used}
    lines += [f'[ext_resource type="Material" path="{paths[m]}" id="{m}"]' for m in used]
    lines += ["", f'[node name="{name}" type="Node3D"]', "", '[node name="Model" parent="." instance=ExtResource("model")]', ""]
    for n in nodes:
        lines += [f'[node name="{n}" parent="Model"]', f'surface_material_override/0 = ExtResource("{material_of[n]}")', ""]
    lines += ['[editable path="Model"]', ""]
    (asset / f"{name}.tscn").write_text("\n".join(lines))
    if (asset / "interior.json").exists():      # interior.py hollows the model; it reads the solid one from source/
        (asset / "source").mkdir(exist_ok=True); (asset / "source" / ".gdignore").touch()
        shutil.copy(asset / f"{name}.glb", asset / "source" / f"{name}_solid.glb")
        print(f"{name} has an interior: run `uv run interior.py {asset}` next")
    print(json.dumps({"nodes": len(nodes), "materials": used, "finishes": {n: f for n, f in finish_of.items() if not n.endswith("_port")}}, indent=1))


if __name__ == "__main__":
    main()
