"""Pack a generated asset into one HTML page with a 3D viewer (drag to rotate), for review outside Godot.

    uv run --project tools/cadkit python tools/asset_viewer/pack.py <asset folder> <out.html> [--title "..."] [--only a.glb,b.glb]

It embeds every GLB in the folder (or the ones named), and for a baked part its `<stem>_{normal,ao,edges}.png` maps,
scaled to MAP_PX. Surfaces are coloured by palette role (cadkit.library); roles with a worn look in the game get an
approximation of it from the edge mask. The mesh, UVs and baked maps are the game's own; the shading is three.js, not
the game's shaders, so read it for form, edges and wear placement, not for final colour.
"""
import argparse
import base64
import io
import json
import struct
from pathlib import Path

from PIL import Image

from cadkit import library

MAP_PX = 1024
# Roles whose game look wears through to bare metal (VertexColorFix.ROLE_LOOKS), and how strongly to show it here.
WORN = {"control_interface": 1.0, "hull_metal": 0.8, "interior_panel": 0.8, "interior_dark": 0.6, "trim_black": 0.25}
METAL = {"infra_metal": 0.6, "infra_metal_light": 0.6, "pipe_metal": 0.6}
BARE = (0.62, 0.63, 0.66)       # bare steel under the paint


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
    a = ap.parse_args()
    only = [n for n in a.only.split(",") if n]
    glbs = sorted(p for p in a.folder.glob("*.glb") if not only or p.name in only)
    if not glbs:
        raise SystemExit(f"no GLB in {a.folder}")
    palette_roles, swatches = library.roles(), library.swatches()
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
            roles[name] = {"color": list(swatches[r["swatch"]]), "roughness": 0.75 if name in WORN else 0.5,
                           "metalness": METAL.get(name, 0.0), "wear": WORN.get(name, 0.0),
                           "glow": list(swatches[r["glow"]]) if r["glow"] else None}
    size = " x ".join(f"{h - l:.2f}" for l, h in zip(lo, hi)) + " m"
    title = a.title or a.folder.name.replace("_", " ").capitalize()
    baked_n = sum(1 for p in parts if p["maps"])
    data = {"parts": parts, "roles": roles, "bare": list(BARE), "size": size,
            "note": f"{len(parts)} part{'s' if len(parts) != 1 else ''}, {baked_n} with baked maps"}
    search = (f"A 3D viewer for the {title.lower()} game asset from Silent Water. Drag to rotate the model, zoom and pan, "
              "and switch between the worn look, plain role colours, the baked edge mask, occlusion and normals, or a wireframe.")
    html = (Path(__file__).with_name("template.html").read_text()
            .replace("__TITLE__", title).replace("__SEARCH__", search).replace("__DATA__", json.dumps(data)))
    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_text(html)
    print(f"{a.out}: {len(html) / 1e6:.1f} MB, {len(parts)} parts, roles {sorted(roles)}")


if __name__ == "__main__":
    main()
