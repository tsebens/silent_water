# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "scikit-image", "pillow"]
# ///
"""Move the baked scripted model into the Godot project: mesh, part maps, materials and a scene (#2262).

    uv run godot_export.py <work_dir> <asset_dir> [--paint Metal045B --dark Metal046B --worn Metal055A]

<work_dir> holds baked/ (bake_parts.py), regions/regions.json (regions.py) and material_library/ (fetch_materials.py).
<asset_dir> is a folder in the project, e.g. assets/models/vehicles/scout_template. Writes there:

- `<name>.glb`: the whole model, port copies included, with UVs and tangents and no textures inside (Blender strips
  them from baked/model_baked.glb). Nodes are named `<part>__<Solid>`.
- `maps/<part>_normal.png`, `maps/<part>_wear.png` (R occlusion, G convex edges) and `maps/<part>_paint.png` (R trim
  paint, G dark coating). The paint map is the baked base colour sorted into the template's colour groups and merged
  into materials the way materials.py does, so each surface gets the finish the source shows there.
- `materials/<part>.tres`: the edge-wear paint shader with that part's maps, the three chosen library surfaces, and
  body, trim and dark colours measured from the baked base colour (medians over each material's pixels).
- `materials/glass.tres` for the dome's glass, and `<name>.tscn`, which instances the GLB and gives every mesh its
  material.

Also writes a plain version, `<name>_plain.tscn` with `materials_plain/<part>__<Solid>.tres`: the same mesh and
shader with nothing carried over from the source's surface. The baked normal map is switched off and each solid is
one finish all over (body paint, trim or dark), taken from materials.py's verdict for the solid
(<work_dir>/materials/materials.json) or else the part script's MATERIALS (model/model.json). Only the wear map, which
is baked from the scripted geometry itself, is kept. This is the constructed model as it is, without the source's
detail painted onto it.

And a painted version, `<name>_painted.tscn` with `materials_painted/<part>.tres` and `maps/<part>_painted.png`: the
plain version plus the source's paintwork redrawn cleanly. Each solid keeps its one finish, and on body-paint solids
the source's paintwork is painted on. Trim stripes come from colour: the classified base colour smoothed (about
1.5 cm), patches under 0.03 m2 dropped, small holes filled. Dark panels come from scripts, because dark in the source
is as often shading as paint: each fitted painted feature in <work_dir>/paint/ (paint_feature.py) is drawn where its
outline meets the part. Needs the solid and position maps (`bake_parts.py --kinds solid position`).

The chosen library surfaces are copied to assets/materials/library/<id>/ if they are not there yet.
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
from scipy import ndimage as ndi
from skimage.color import lab2rgb, rgb2lab
from skimage.measure import label, regionprops

REPO = Path(__file__).resolve().parents[2]
SHADER = "res://assets/materials/shaders/edge_wear_paint.gdshader"
LIBRARY = REPO / "assets/materials/library"
GLASS_NODES = {"dome__Glass"}
FEATURE_BLUR_M = 0.015          # painted features are smoothed by this much
FEATURE_MIN_M2 = 0.03           # and dropped when smaller than this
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


def material_of(rgb: np.ndarray) -> str:
    """As materials.py: warm and mid-light is trim, dark is dark, the rest is body paint."""
    light, _, warm = rgb2lab(np.array(rgb, float)[None, None] / 255.0)[0, 0]
    if light < 24:
        return "dark"
    return "trim" if warm > 15 else "paint"


def clean_features(raw: np.ndarray, allowed: np.ndarray, px_per_m: float, solidity: float = 0.0) -> np.ndarray:
    """Tidy a classified mask into painted features: smooth outlines, no specks, no pinholes, optionally compact only."""
    mask = (ndi.gaussian_filter(raw.astype(np.float32), FEATURE_BLUR_M * px_per_m) > 0.5) & allowed
    least = FEATURE_MIN_M2 * px_per_m ** 2
    holes = label(~mask & allowed, connectivity=1)
    small = np.bincount(holes.ravel()) < least; small[0] = False
    mask |= small[holes]
    lab = label(mask, connectivity=1)
    keep = np.zeros(lab.max() + 1, bool)
    for r in regionprops(lab):
        keep[r.label] = r.area >= least and r.solidity >= solidity
    return keep[lab]


def classify(work: Path, part: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """A part's baked base colour, the same in Lab, and each pixel's material (paint, trim or dark) by nearest colour group."""
    groups = json.loads((work / "regions/regions.json").read_text())["groups"]
    centres = np.array([[int(g["colour"][i:i + 2], 16) for i in (1, 3, 5)] for g in groups], float)
    centre_lab = rgb2lab(centres[None] / 255.0)[0]
    kinds = np.array([material_of(c) for c in centres])
    base = np.asarray(Image.open(work / f"baked/{part}_basecolor.png").convert("RGB"), float)
    lab = rgb2lab(base / 255.0)
    return base, lab, kinds[np.argmin(((lab[:, :, None, :] - centre_lab[None, None]) ** 2).sum(-1), axis=-1)]


def res(path: Path) -> str:
    return "res://" + path.resolve().relative_to(REPO).as_posix()


def colour(rgb: np.ndarray) -> str:
    return "Color(%.4f, %.4f, %.4f, 1)" % tuple(np.asarray(rgb, float) / 255.0)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("work"); ap.add_argument("asset")
    ap.add_argument("--paint", default="Metal045B"); ap.add_argument("--dark", default="Metal046B"); ap.add_argument("--worn", default="Metal055A")
    args = ap.parse_args()
    work, asset = Path(args.work), Path(args.asset).resolve()
    name = asset.name
    (asset / "maps").mkdir(parents=True, exist_ok=True); (asset / "materials").mkdir(exist_ok=True)

    # The library surfaces.
    means = {}
    for use, mid in (("paint", args.paint), ("dark", args.dark), ("worn", args.worn)):
        dst = LIBRARY / mid; dst.mkdir(parents=True, exist_ok=True)
        for f in ("basecolor.jpg", "normal.jpg", "roughness.jpg", "source.json"):
            if not (dst / f).exists():
                shutil.copy(work / "material_library" / mid / f, dst / f)
        lin = (np.asarray(Image.open(dst / "basecolor.jpg").convert("RGB"), float) / 255.0) ** 2.2      # the shader reads it as linear light
        means[use] = float((lin @ [0.2126, 0.7152, 0.0722]).mean())

    # The mesh.
    with tempfile.NamedTemporaryFile("w", suffix=".py", delete=False) as f:
        f.write(STRIP)
    done = subprocess.run([os.environ.get("BLENDER_BIN", "blender"), "-b", "--factory-startup", "-P", f.name, "--",
                           str(work / "baked/model_baked.glb"), str(asset / f"{name}.glb")], capture_output=True, text=True)
    nodes = next((l.split()[1:] for l in done.stdout.splitlines() if l.startswith("NODES ")), None)
    if not nodes:
        raise SystemExit("Blender failed:\n" + (done.stdout + done.stderr)[-2000:])

    # The part maps, and the colours each material has in the source.
    parts = sorted({n.split("__")[0] for n in nodes})
    pools: dict[str, list] = {"paint": [], "trim": [], "dark": []}
    raw = {}
    for part in parts:
        base, lab, kind = classify(work, part)
        found = base.sum(-1) > 12
        raw[part] = ((kind == "trim") & found, (kind == "dark") & found)
        size = max(3, base.shape[0] // 256) | 1                    # a smoothing window of about 4 mm on the map, odd
        trim = ndi.median_filter((kind == "trim").astype(np.uint8), size=size)
        dark = ndi.median_filter((kind == "dark").astype(np.uint8), size=size)
        Image.fromarray(np.dstack([trim * 255, dark * 255, np.zeros_like(trim)]).astype(np.uint8)).save(asset / "maps" / f"{part}_paint.png")
        ao = np.asarray(Image.open(work / f"baked/{part}_ao.png").convert("L"))
        edges = np.asarray(Image.open(work / f"baked/{part}_edges.png").convert("L"))
        Image.fromarray(np.dstack([ao, edges, np.zeros_like(ao)])).save(asset / "maps" / f"{part}_wear.png")
        Image.open(work / f"baked/{part}_normal.png").convert("RGB").save(asset / "maps" / f"{part}_normal.png")
        for k, mask in (("paint", (trim == 0) & (dark == 0)), ("trim", trim == 1), ("dark", dark == 1)):
            pools[k].append(lab[mask & (base.sum(-1) > 12)])       # black is where the bake found no source
    # A material's colour: the median of its pixels, but lifted to the lighter end of them, because the source's
    # texture has shading baked in and the shader adds its own.
    tints = {}
    for k, chunks in pools.items():
        px = np.vstack(chunks)
        lit = px[px[:, 0] >= np.quantile(px[:, 0], 0.5)]
        tints[k] = np.clip(lab2rgb(np.median(lit, axis=0)[None, None])[0, 0], 0, 1) * 255

    # Materials.
    lib = {use: res(LIBRARY / mid) for use, mid in (("paint", args.paint), ("dark", args.dark), ("worn", args.worn))}
    for part in parts:
        ext, body, i = [f'[ext_resource type="Shader" path="{SHADER}" id="1"]'], [], 2
        def tex(param: str, path: str) -> None:
            nonlocal i
            ext.append(f'[ext_resource type="Texture2D" path="{path}" id="{i}"]'); body.append(f'shader_parameter/{param} = ExtResource("{i}")'); i += 1
        tex("baked_normal", res(asset / "maps" / f"{part}_normal.png")); tex("wear_map", res(asset / "maps" / f"{part}_wear.png")); tex("paint_map", res(asset / "maps" / f"{part}_paint.png"))
        for use in ("paint", "dark", "worn"):
            tex(f"{use}_albedo", lib[use] + "/basecolor.jpg"); tex(f"{use}_normal", lib[use] + "/normal.jpg"); tex(f"{use}_roughness", lib[use] + "/roughness.jpg")
            body.append(f"shader_parameter/{use}_albedo_mean = {means[use]:.4f}")
        body += [f"shader_parameter/paint_color = {colour(tints['paint'])}", f"shader_parameter/trim_color = {colour(tints['trim'])}",
                 f"shader_parameter/dark_color = {colour(tints['dark'])}"]
        (asset / "materials" / f"{part}.tres").write_text(f'[gd_resource type="ShaderMaterial" load_steps={i} format=3]\n\n' + "\n".join(ext)
                                                          + f'\n\n[resource]\nresource_name = "{part}"\nshader = ExtResource("1")\n' + "\n".join(body) + "\n")
    (asset / "materials" / "glass.tres").write_text('[gd_resource type="StandardMaterial3D" format=3]\n\n[resource]\nresource_name = "glass"\n'
                                                    f"albedo_color = {colour(tints['dark'] * 0.6)}\nmetallic = 0.0\nroughness = 0.06\nclearcoat_enabled = true\nclearcoat = 0.6\n")

    # The plain version: one finish per solid, no baked normals.
    (asset / "materials_plain").mkdir(exist_ok=True)
    for finish, rgb in (("paint", (0, 0, 0)), ("trim", (255, 0, 0)), ("dark", (0, 255, 0))):
        Image.new("RGB", (4, 4), rgb).save(asset / "maps" / f"finish_{finish}.png")
    verdict = {}
    if (work / "materials/materials.json").exists():
        for r in json.loads((work / "materials/materials.json").read_text())["solids"]:
            verdict[r["solid"].replace("/", "__") if "/" in r["solid"] else f"{r['part']}__{r['solid']}"] = r["material"].replace("dark_warm", "dark")
    for entry in json.loads((work / "model/model.json").read_text())["parts"]:
        for solid, finish in entry.get("materials", {}).items():
            verdict[f"{entry['part']}__{solid}"] = finish               # the part script's own word wins
    finishes = {}
    for n in nodes:
        solid = n.removesuffix("_port")
        if solid in finishes or n in GLASS_NODES:
            continue
        finishes[solid] = verdict.get(solid, "paint")
        text = (asset / "materials" / f"{solid.split('__')[0]}.tres").read_text()
        text = text.replace(res(asset / "maps" / f"{solid.split('__')[0]}_paint.png"), res(asset / "maps" / f"finish_{finishes[solid]}.png"))
        text = text.replace(f'resource_name = "{solid.split("__")[0]}"', f'resource_name = "{solid}"') + "shader_parameter/baked_normal_strength = 0.0\n"
        (asset / "materials_plain" / f"{solid}.tres").write_text(text)
    lines = [f'[gd_scene load_steps={len(finishes) + 3} format=3]', "", f'[ext_resource type="PackedScene" path="{res(asset / (name + ".glb"))}" id="model"]',
             f'[ext_resource type="Material" path="{res(asset / "materials" / "glass.tres")}" id="glass"]']
    lines += [f'[ext_resource type="Material" path="{res(asset / "materials_plain" / (k + ".tres"))}" id="{k}"]' for k in finishes]
    lines += ["", f'[node name="{name}_plain" type="Node3D"]', "", '[node name="Model" parent="." instance=ExtResource("model")]', ""]
    for n in nodes:
        lines += [f'[node name="{n}" parent="Model"]', f'surface_material_override/0 = ExtResource("{"glass" if n in GLASS_NODES else n.removesuffix("_port")}")', ""]
    lines += ['[editable path="Model"]', ""]
    (asset / f"{name}_plain.tscn").write_text("\n".join(lines))
    print(json.dumps({"plain_finishes": finishes}, indent=1))

    # The painted version: the plain finishes, with the source's stripes and panels redrawn on body-paint solids.
    (asset / "materials_painted").mkdir(exist_ok=True)
    px_per_m = {p["part"]: p["px_per_m"] for p in json.loads((work / "baked/bake.json").read_text())}
    painted = {}
    from paint_feature import covers                 # here, because paint_feature imports this module
    scripted = [json.loads(f.read_text()) for f in sorted((work / "paint").glob("*.json"))]
    for part in parts:
        ids = np.asarray(Image.open(work / f"baked/{part}_solid.png").convert("L"))
        index = np.rint(ids / 20.0).astype(int) * (np.abs(ids - np.rint(ids / 20.0) * 20) < 3)      # in-between greys are island margins
        near = ndi.distance_transform_edt(index == 0, return_distances=False, return_indices=True)
        index = index[near[0], near[1]]                                                           # margins take the nearest solid
        names = json.loads((work / f"baked/{part}_solids.json").read_text())
        base = np.array(["paint"] + [finishes.get(f"{part}__{n}", "paint") for n in names])[index]
        trim = clean_features(raw[part][0], base == "paint", px_per_m[part])
        dark = np.zeros_like(trim)
        for feature in scripted:
            if part in feature["hosts"]:
                on = covers(np.load(work / f"baked/{part}_position.npz")["position"], feature)
                if feature["solids"]:
                    on &= np.isin(index, [names.index(n) + 1 for n in feature["solids"] if n in names])
                dark |= on & (feature["paint"] == "dark"); trim = (trim | (on & (feature["paint"] == "trim"))) & ~dark
        painted[part] = {"trim_m2": round(float(trim.sum()) / px_per_m[part] ** 2, 3), "dark_m2": round(float(dark.sum()) / px_per_m[part] ** 2, 3)}
        trim |= base == "trim"; dark = (dark | (base == "dark")) & ~trim
        Image.fromarray(np.dstack([trim * 255, dark * 255, np.zeros_like(trim)]).astype(np.uint8)).save(asset / "maps" / f"{part}_painted.png")
        text = (asset / "materials" / f"{part}.tres").read_text().replace(f"{part}_paint.png", f"{part}_painted.png")
        (asset / "materials_painted" / f"{part}.tres").write_text(text + "shader_parameter/baked_normal_strength = 0.0\n")
    used = parts + ["glass"]
    lines = [f'[gd_scene load_steps={len(used) + 2} format=3]', "", f'[ext_resource type="PackedScene" path="{res(asset / (name + ".glb"))}" id="model"]',
             f'[ext_resource type="Material" path="{res(asset / "materials" / "glass.tres")}" id="glass"]']
    lines += [f'[ext_resource type="Material" path="{res(asset / "materials_painted" / (p + ".tres"))}" id="{p}"]' for p in parts]
    lines += ["", f'[node name="{name}_painted" type="Node3D"]', "", '[node name="Model" parent="." instance=ExtResource("model")]', ""]
    for n in nodes:
        lines += [f'[node name="{n}" parent="Model"]', f'surface_material_override/0 = ExtResource("{"glass" if n in GLASS_NODES else n.split("__")[0]}")', ""]
    lines += ['[editable path="Model"]', ""]
    (asset / f"{name}_painted.tscn").write_text("\n".join(lines))
    print(json.dumps({"painted_features": painted}, indent=1))

    # The scene.
    used = parts + ["glass"]
    lines = [f'[gd_scene load_steps={len(used) + 2} format=3]', "", f'[ext_resource type="PackedScene" path="{res(asset / (name + ".glb"))}" id="model"]']
    lines += [f'[ext_resource type="Material" path="{res(asset / "materials" / (p + ".tres"))}" id="{p}"]' for p in used]
    lines += ["", f'[node name="{name}" type="Node3D"]', "", '[node name="Model" parent="." instance=ExtResource("model")]', ""]
    for n in nodes:
        mat = "glass" if n in GLASS_NODES else n.split("__")[0]
        lines += [f'[node name="{n}" parent="Model"]', f'surface_material_override/0 = ExtResource("{mat}")', ""]
    lines += ['[editable path="Model"]', ""]
    (asset / f"{name}.tscn").write_text("\n".join(lines))
    print(json.dumps({"nodes": len(nodes), "parts": parts, "albedo_means": means,
                      "colours": {k: "#%02x%02x%02x" % tuple(int(round(v)) for v in t) for k, t in tints.items()}}, indent=1))


if __name__ == "__main__":
    main()
