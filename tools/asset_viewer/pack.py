"""Pack a generated asset into one HTML page with a 3D viewer (drag to rotate), for review outside Godot.

    uv run --project tools/cadkit python tools/asset_viewer/pack.py <asset folder> <out.html> [--title "..."] [--only a.glb,b.glb]
        [--godot [scene.tscn]] [--frames 36] [--elevations=-20,15,50]

It embeds every GLB in the folder (or the ones named), and for a baked part its `<stem>_{normal,ao,edges}.png` maps,
scaled to MAP_PX. Surfaces are coloured by palette role (cadkit.library); a role with a look in the game
(VertexColorFix.ROLE_LOOKS) gets that look's own colours and wear mask, computed as the wear shader computes it. The mesh, UVs and baked maps are the game's own; the shading is three.js, not
the game's shaders, so read it for form, edges and wear placement, not for final colour.

`--godot` adds the exact picture: it renders the asset's scene in Godot (tests/scene_shot.tscn, the review renderer and
its "white" light) from a ring of cameras at each elevation, and the page steps through those frames as you drag. The
lights stay fixed in the world and the camera walks round, as in the game. Needs `godot`, `xvfb-run` and a Vulkan driver.
The live view's lights copy the same rig (LIGHTS below mirrors tests/scene_shot.gd: keep the two in step).
"""
import argparse
import base64
import io
import json
import math
import re
import struct
import subprocess
import tempfile
from pathlib import Path

from PIL import Image

from cadkit import library

MAP_PX = 1024
DETAIL_PX = 256
METAL = {"infra_metal": 0.6, "infra_metal_light": 0.6, "pipe_metal": 0.6}
# The wear shader's own defaults (assets/palette/shaders/wear_blend.gdshader), for parameters a look leaves alone.
WEAR_DEFAULTS = {"base_color": [0.42, 0.44, 0.46], "worn_color": [0.78, 0.78, 0.76], "base_roughness": 0.7, "worn_roughness": 1.0, "worn_albedo_mean": 0.8,
                 "base_metallic": 0.0, "worn_metallic": 1.0, "tile": 6.0, "edge_lo": 0.15, "edge_hi": 0.55, "edge_strength": 1.0,
                 "base_wear": 0.0, "ao_protects": 0.6, "breakup_scale": 3.0, "breakup_strength": 0.6, "ao_darken": 0.5}

# The review renderer's rig (tests/scene_shot.gd, _lights and _set_light). Colours are sRGB, as Godot takes them.
LIGHTS = {"key_dir": [-50.0, -35.0], "fill_pos": [1.5, 2.2, 2.5], "fill_range": 8.0, "ground": [0.02, 0.05, 0.06],
          "white": {"color": [1.0, 0.97, 0.92], "key": 1.1, "fill": 0.6, "ambient": [0.55, 0.6, 0.62], "ambient_energy": 0.45},
          "red": {"color": [1.0, 0.12, 0.08], "key": 0.9, "fill": 0.8, "ambient": [0.35, 0.05, 0.04], "ambient_energy": 0.45}}
FOV = 40.0                      # vertical, degrees: the turntable cameras and the live camera share it
FRAME_PX = (960, 600)           # scene_shot renders 1280 x 800
REPO = Path(__file__).resolve().parents[2]


def godot_frames(scene: Path, lo: list[float], hi: list[float], n: int, elevations: list[float]) -> dict:
    """Render `scene` from n azimuths at each elevation; return the frames (elevation-major) and the orbit they used."""
    c = [(a + b) / 2 for a, b in zip(lo, hi)]
    r = math.dist(lo, hi) / 2
    dist = r / math.sin(math.radians(FOV / 2)) * 1.05
    cams = []
    for e, el in enumerate(elevations):
        for i in range(n):
            az, ph = 2 * math.pi * i / n, math.radians(el)
            pos = [c[0] + dist * math.cos(ph) * math.sin(az), c[1] + dist * math.sin(ph), c[2] + dist * math.cos(ph) * math.cos(az)]
            cams.append({"name": f"f{e}_{i:03d}", "pos": pos, "look_at": c, "fov": FOV, "light": "white"})
    with tempfile.TemporaryDirectory() as tmp:
        spec = Path(tmp) / "cameras.json"
        spec.write_text(json.dumps(cams))
        res = "res://" + scene.resolve().relative_to(REPO).as_posix()
        subprocess.run(["xvfb-run", "-a", "godot", "--path", str(REPO), "--rendering-driver", "vulkan", "res://tests/scene_shot.tscn",
                        "--", res, tmp, str(spec)], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        frames = []
        for cam in cams:
            buf = io.BytesIO()
            Image.open(Path(tmp) / f"{cam['name']}.png").convert("RGB").resize(FRAME_PX, Image.LANCZOS).save(buf, "JPEG", quality=84)
            frames.append(data_uri(buf.getvalue(), "image/jpeg"))
    return {"frames": frames, "n": n, "elevations": elevations, "center": c, "dist": dist}


def role_looks() -> dict[str, str]:
    """Role -> look name, read from the import script that binds them (VertexColorFix.ROLE_LOOKS)."""
    src = (REPO / "assets/import/vertex_color_fix.gd").read_text()
    block = src[src.index("const ROLE_LOOKS"):]
    looks = {role: re.findall(r'&"(\w+)"', names) for role, names in re.findall(r'&"(\w+)": \[([^\]]*)\]', block[:block.index("}")])}
    # a role lists its looks best first; the viewer draws the first one it can (a wear_blend look)
    return {role: next((n for n in names if look_is_drawable(n)), names[0]) for role, names in looks.items() if names}


def look_is_drawable(name: str) -> bool:
    """Whether the viewer's live shading can draw this look: it ports wear_blend only."""
    path = REPO / f"assets/palette/looks/{name}.tres"
    return path.is_file() and "wear_blend.gdshader" in path.read_text()


def look(name: str) -> dict | None:
    """A look's wear-shader parameters and its two tiling albedo details, read from its .tres."""
    path = REPO / f"assets/palette/looks/{name}.tres"
    if not path.is_file():
        return None
    src = path.read_text()
    if "wear_blend.gdshader" not in src:
        return None
    ext = dict(re.findall(r'\[ext_resource [^\]]*path="res://([^"]+)" id="([^"]+)"', src))
    ext = {v: k for k, v in ext.items()}
    out = dict(WEAR_DEFAULTS)
    for key, val in re.findall(r"^shader_parameter/(\w+) = (.+)$", src, re.M):
        if key in ("base_albedo", "worn_albedo"):
            ref = re.search(r'ExtResource\("([^"]+)"\)', val)
            img = Image.open(REPO / ext[ref.group(1)]).convert("RGB").resize((DETAIL_PX, DETAIL_PX), Image.LANCZOS)
            buf = io.BytesIO()
            img.save(buf, "PNG", optimize=True)
            out[key] = data_uri(buf.getvalue(), "image/png")
        elif key in WEAR_DEFAULTS:
            col = re.match(r"Color\(([^)]+)\)", val)
            out[key] = [float(v) for v in col.group(1).split(",")][:3] if col else float(val)
    return out


def data_uri(raw: bytes, mime: str) -> str:
    return f"data:{mime};base64," + base64.b64encode(raw).decode()


def glb_info(raw: bytes) -> tuple[list[str], list[float], list[float]]:
    n = struct.unpack("<I", raw[12:16])[0]
    doc = json.loads(raw[20:20 + n])
    lo, hi = [1e9] * 3, [-1e9] * 3
    for mesh in doc.get("meshes", []):
        for prim in mesh["primitives"]:
            acc = doc["accessors"][prim["attributes"]["POSITION"]]
            lo = [min(a, b) for a, b in zip(lo, acc["min"])]
            hi = [max(a, b) for a, b in zip(hi, acc["max"])]
    return [m["name"] for m in doc.get("materials", [])], lo, hi


def map_uri(path: Path) -> str:
    img = Image.open(path).convert("RGB")
    if max(img.size) > MAP_PX:
        img = img.resize((MAP_PX, MAP_PX), Image.LANCZOS)
    buf = io.BytesIO()
    img.save(buf, "PNG", optimize=True)
    return data_uri(buf.getvalue(), "image/png")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("folder", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--title")
    ap.add_argument("--only", default="")
    ap.add_argument("--godot", nargs="?", const="", help="add Godot-rendered turntable frames of this scene (default: <folder>/<folder name>.tscn)")
    ap.add_argument("--frames", type=int, default=36)
    ap.add_argument("--elevations", default="-20,15,50")
    a = ap.parse_args()
    only = [n for n in a.only.split(",") if n]
    glbs = sorted(p for p in a.folder.glob("*.glb") if not only or p.name in only)
    if not glbs:
        raise SystemExit(f"no GLB in {a.folder}")
    palette_roles, swatches = library.roles(), library.swatches()
    looks = role_looks()
    parts, roles, lo, hi = [], {}, [1e9] * 3, [-1e9] * 3
    for glb in glbs:
        raw = glb.read_bytes()
        names, plo, phi = glb_info(raw)
        lo, hi = [min(x, y) for x, y in zip(lo, plo)], [max(x, y) for x, y in zip(hi, phi)]
        maps = {k: glb.with_name(f"{glb.stem}_{k}.png") for k in ("normal", "ao", "edges")}
        baked = all(m.is_file() for m in maps.values())
        parts.append({"name": glb.stem, "glb": data_uri(raw, "model/gltf-binary"),
                      "maps": {k: map_uri(m) for k, m in maps.items()} if baked else None})
        for name in names:
            if name not in palette_roles:
                continue
            r = palette_roles[name]
            roles[name] = {"color": list(swatches[r["swatch"]]), "roughness": 0.75 if name in looks else 0.5,
                           "metalness": METAL.get(name, 0.0), "look": look(looks[name]) if baked and name in looks else None,
                           "glow": list(swatches[r["glow"]]) if r["glow"] else None}
    size = " x ".join(f"{h - l:.2f}" for l, h in zip(lo, hi)) + " m"
    title = a.title or a.folder.name.replace("_", " ").capitalize()
    baked_n = sum(1 for p in parts if p["maps"])
    godot = None
    if a.godot is not None:
        scene = Path(a.godot) if a.godot else a.folder / f"{a.folder.name}.tscn"
        godot = godot_frames(scene, lo, hi, a.frames, [float(v) for v in a.elevations.split(",")])
    data = {"parts": parts, "roles": roles, "size": size, "lights": LIGHTS, "fov": FOV, "godot": godot,
            "note": f"{len(parts)} part{'s' if len(parts) != 1 else ''}, {baked_n} with baked maps"}
    search = (f"A 3D viewer for the {title.lower()} game asset from Silent Water. Drag to rotate the model, zoom and pan, "
              "step through renders made in the game engine, and switch between the worn look, plain role colours, the baked edge mask, occlusion and normals, or a wireframe.")
    html = (Path(__file__).with_name("template.html").read_text()
            .replace("__TITLE__", title).replace("__SEARCH__", search).replace("__DATA__", json.dumps(data)))
    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_text(html)
    print(f"{a.out}: {len(html) / 1e6:.1f} MB, {len(parts)} parts, roles {sorted(roles)}")


if __name__ == "__main__":
    main()
