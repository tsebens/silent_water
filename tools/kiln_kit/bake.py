"""Bake a structure built by `build.py` into a game asset, by the power plant's route (#2373).

    python3 tools/kiln_kit/bake.py <structure> <work_dir> <asset_dir> <stem> [--bevel 0.03] [--edge 0.12] [--size 2048]
        [--metal-wear]

<work_dir> holds `build.py`'s output (`<structure>.glb`, `.sockets.json`, `.report.json`). Writes into <asset_dir>
(a folder under assets/models/): `<stem>.glb`, `maps/<stem>_{normal,ao,edges}.png`, `materials/concrete_cast.tres` and
`concrete_cast_dark.tres` (the concrete wear shader on this asset's maps), `<stem>.tscn` (the model under a
SurfaceMaterialMap), `<stem>.sockets.json` and `<stem>.report.json`. Then run `godot --headless --path . --import`.

Steps: prep (join the parts, cull buried faces, bevel a high-poly), cadkit's baker (UVs, normal, AO), a wide edge
mask at the structure's scale. `--metal-wear` also writes `materials/steel_worn.tres` (the `painted_steel` look on this
asset's maps, a MaterialInstance) and puts it on the `infra_metal` and `infra_metal_light` surfaces. `--bevel` is the high-poly's edge bevel, `--edge` the edge mask's radius, both metres.
"""
import argparse
import json
import shutil
import subprocess
import sys
from pathlib import Path

from PIL import Image

REPO = Path(__file__).resolve().parents[2]
PLANT = REPO / "tools" / "kiln_spike" / "plant"
BAKER = REPO / "tools" / "cadkit" / "cadkit" / "blender_bake_bpy.py"
PLANT_MATERIALS = REPO / "assets" / "models" / "facilities" / "power_plant" / "hall" / "materials"
PLANT_MAPS = "res://assets/models/facilities/power_plant/hall/maps/power_plant_hall"
# Palette role of each material name the kit writes, for the scene's SurfaceMaterialMap. The two concretes get this
# asset's own wear materials; the rest are palette roles.
ROLES = ["trim_black", "infra_metal", "infra_metal_light", "pipe_metal", "infra_lamp_amber", "infra_lamp_red", "hazard_stripe"]


METAL_WEAR_ROLES = ("infra_metal", "infra_metal_light")
# The worn steel material: the `painted_steel` look (wear_blend.gdshader) with this asset's baked maps (docs/palette.md).
STEEL_WORN = """[gd_resource type="ShaderMaterial" script_class="MaterialInstance" load_steps=6 format=3]

[ext_resource type="Texture2D" path="{normal}" id="1"]
[ext_resource type="Texture2D" path="{ao}" id="2"]
[ext_resource type="Texture2D" path="{edges}" id="3"]
[ext_resource type="Material" path="res://assets/palette/looks/painted_steel.tres" id="4"]
[ext_resource type="Script" path="res://src/palette/material_instance.gd" id="5"]

[resource]
resource_name = "steel_worn"
script = ExtResource("5")
parent = ExtResource("4")
overrides = {{
&"ao_map": ExtResource("2"),
&"baked_normal": ExtResource("1"),
&"edge_map": ExtResource("3")
}}
"""


def blender(script: Path, *args: str) -> None:
    run = subprocess.run(["blender", "-b", "--factory-startup", "--python-exit-code", "1", "-P", str(script), "--", *args],
                         capture_output=True, text=True)
    for line in run.stdout.splitlines():
        if line.startswith(("[prep]", "[bake]", "[edges]")):
            print(line)
    if run.returncode != 0:
        print(run.stdout[-3000:], run.stderr[-3000:])
        raise SystemExit(1)


def res(path: Path) -> str:
    return "res://" + path.resolve().relative_to(REPO).as_posix()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("structure"); ap.add_argument("work"); ap.add_argument("asset"); ap.add_argument("stem")
    ap.add_argument("--bevel", type=float, default=0.03)
    ap.add_argument("--edge", type=float, default=0.12)
    ap.add_argument("--size", type=int, default=2048)
    ap.add_argument("--metal-wear", action="store_true")
    a = ap.parse_args()
    work, asset = Path(a.work).resolve(), Path(a.asset).resolve()
    prep, maps = work / "prep", work / "maps"
    blender(PLANT / "prep_bake_bpy.py", str(work / f"{a.structure}.glb"), str(prep), a.stem, str(a.bevel), "0.001")
    blender(BAKER, str(prep / f"{a.stem}_hi.glb"), str(maps), "--low", str(prep / f"{a.stem}.glb"), "--size", str(a.size),
            "--edge-radius", str(a.bevel), "--cage", "0.02", "--ray", "0.08", "--smooth-angle", "30", "--hi-smooth-angle", "30")
    blender(PLANT / "bake_edges_bpy.py", str(prep / f"{a.stem}_hi.glb"), str(maps / f"{a.stem}.glb"),
            str(maps / f"{a.stem}_edges_wide.png"), "--size", str(a.size), "--radius", str(a.edge))

    (asset / "maps").mkdir(parents=True, exist_ok=True)
    (asset / "materials").mkdir(exist_ok=True)
    shutil.copy(maps / f"{a.stem}.glb", asset / f"{a.stem}.glb")
    shutil.copy(maps / f"{a.stem}_normal.png", asset / "maps" / f"{a.stem}_normal.png")
    # AO and the wide edge mask are single-channel, as the plant's.
    Image.open(maps / f"{a.stem}_ao.png").convert("L").save(asset / "maps" / f"{a.stem}_ao.png", optimize=True)
    Image.open(maps / f"{a.stem}_edges_wide.png").convert("L").save(asset / "maps" / f"{a.stem}_edges.png", optimize=True)
    for name in ("concrete_cast", "concrete_cast_dark"):
        text = (PLANT_MATERIALS / f"{name}.tres").read_text()
        (asset / "materials" / f"{name}.tres").write_text(text.replace(PLANT_MAPS, res(asset / "maps" / a.stem)))
    shutil.copy(work / f"{a.structure}.sockets.json", asset / f"{a.stem}.sockets.json")
    shutil.copy(work / f"{a.structure}.report.json", asset / f"{a.stem}.report.json")

    used = set(json.loads((work / f"{a.structure}.report.json").read_text())["triangles_by_role"])
    ext = [f'[ext_resource type="Script" path="res://src/lab/surface_material_map.gd" id="1"]',
           f'[ext_resource type="PackedScene" path="{res(asset / (a.stem + ".glb"))}" id="2"]']
    entries = []
    mats = [("concrete", res(asset / "materials" / "concrete_cast.tres")), ("concrete_dark", res(asset / "materials" / "concrete_cast_dark.tres"))]
    steel = asset / "materials" / "steel_worn.tres"
    if a.metal_wear:
        m = res(asset / "maps" / a.stem)
        steel.write_text(STEEL_WORN.format(normal=f"{m}_normal.png", ao=f"{m}_ao.png", edges=f"{m}_edges.png"))
    mats += [(r, res(steel) if a.metal_wear and r in METAL_WEAR_ROLES else f"res://assets/palette/roles/{r}.tres") for r in ROLES]
    for role, path in mats:
        if role in used:
            i = len(ext) + 1
            ext.append(f'[ext_resource type="Material" path="{path}" id="{i}"]')
            entries.append(f'&"{role}": ExtResource("{i}")')
    missing = used - {m[0] for m in mats}
    if missing:
        raise SystemExit(f"no game material for {sorted(missing)}: add the role to ROLES")
    node = "".join(p.capitalize() for p in a.stem.split("_"))
    scene = [f"[gd_scene load_steps={len(ext) + 1} format=3]", "", *ext, "", f'[node name="{node}" type="Node3D"]',
             'script = ExtResource("1")', "materials = Dictionary[StringName, Material]({", ",\n".join(entries), "})", "",
             '[node name="Model" parent="." instance=ExtResource("2")]', ""]
    (asset / f"{a.stem}.tscn").write_text("\n".join(scene))
    print(f"wrote {res(asset / (a.stem + '.tscn'))}")


if __name__ == "__main__":
    main()
