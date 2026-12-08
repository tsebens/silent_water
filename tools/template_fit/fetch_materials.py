# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow"]
# ///
"""Download the candidate pre-made materials listed in material_library.json (#2262).

    uv run fetch_materials.py <out_dir> [--size 1K]

Sources are ambientCG and Poly Haven, both CC0 (no attribution required; the source is recorded all the same). Each
material lands in <out_dir>/<id>/ with the same file names whatever its source: basecolor, normal (OpenGL
convention, which is Godot's), roughness, and metallic, ao and height where the source has them, as JPG, plus
preview.png (the source's own sphere render) and source.json (where it came from, its licence, the files).
Also writes <out_dir>/sheet_materials.png: every material's preview and base colour, grouped by intended use.
Already-downloaded materials are skipped.
"""
import argparse
import io
import json
import urllib.request
import zipfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

AGENT = {"User-Agent": "material-fetch"}
ACG_MAPS = {"Color": "basecolor", "NormalGL": "normal", "Roughness": "roughness", "Metalness": "metallic", "AmbientOcclusion": "ao", "Displacement": "height"}
PH_MAPS = {"Diffuse": "basecolor", "nor_gl": "normal", "Rough": "roughness", "Metal": "metallic", "AO": "ao", "Displacement": "height"}


def get(url: str) -> bytes:
    return urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=120).read()


def fetch_ambientcg(mid: str, size: str, folder: Path) -> dict:
    name = f"{mid}_{size}-JPG"
    files = {}
    with zipfile.ZipFile(io.BytesIO(get(f"https://ambientcg.com/get?file={name}.zip"))) as z:
        for entry in z.namelist():
            kind = entry.rsplit(".", 1)[0].replace(name + "_", "")
            if kind in ACG_MAPS:
                (folder / f"{ACG_MAPS[kind]}.jpg").write_bytes(z.read(entry)); files[ACG_MAPS[kind]] = entry
    (folder / "preview.png").write_bytes(get(f"https://acg-media.struffelproductions.com/file/ambientCG-Web/media/thumbnail/512-PNG/{mid}.png"))
    return {"page": f"https://ambientcg.com/view?id={mid}", "licence": "CC0 1.0", "files": files}


def fetch_polyhaven(mid: str, size: str, folder: Path) -> dict:
    listing = json.loads(get(f"https://api.polyhaven.com/files/{mid}"))
    files = {}
    for kind, ours in PH_MAPS.items():
        if kind in listing and size.lower() in listing[kind] and "jpg" in listing[kind][size.lower()]:
            url = listing[kind][size.lower()]["jpg"]["url"]
            (folder / f"{ours}.jpg").write_bytes(get(url)); files[ours] = url
    (folder / "preview.png").write_bytes(get(f"https://cdn.polyhaven.com/asset_img/thumbs/{mid}.png?height=512"))
    return {"page": f"https://polyhaven.com/a/{mid}", "licence": "CC0 1.0", "files": files}


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("out"); ap.add_argument("--size", default="1K")
    args = ap.parse_args()
    out = Path(args.out); out.mkdir(parents=True, exist_ok=True)
    wanted = json.loads((Path(__file__).parent / "material_library.json").read_text())["materials"]
    for m in wanted:
        folder = out / m["id"]
        if not (folder / "source.json").exists():
            folder.mkdir(exist_ok=True)
            info = (fetch_ambientcg if m["source"] == "ambientcg" else fetch_polyhaven)(m["id"], args.size, folder)
            (folder / "source.json").write_text(json.dumps({**m, "size": args.size, **info}, indent=1) + "\n")
        print(m["id"], sorted(p.name for p in folder.glob("*.jpg")))
    uses = list(dict.fromkeys(m["use"] for m in wanted))
    cell, font = 260, ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 20)
    widest = max(sum(m["use"] == u for m in wanted) for u in uses)
    sheet = Image.new("RGB", (160 + widest * (cell * 2 + 30), len(uses) * (cell + 50) + 10), (42, 45, 49)); draw = ImageDraw.Draw(sheet)
    for r, use in enumerate(uses):
        draw.text((12, r * (cell + 50) + 40 + cell // 2), use, fill=(235, 235, 235), font=font)
        for c, m in enumerate(x for x in wanted if x["use"] == use):
            x, y = 160 + c * (cell * 2 + 30), r * (cell + 50) + 40
            pv = Image.open(out / m["id"] / "preview.png").convert("RGBA").resize((cell, cell))
            bg = Image.new("RGBA", pv.size, (60, 62, 66, 255)); bg.alpha_composite(pv); sheet.paste(bg.convert("RGB"), (x, y))
            sheet.paste(Image.open(out / m["id"] / "basecolor.jpg").convert("RGB").resize((cell, cell)), (x + cell, y))
            draw.text((x, y - 28), f"{m['id']} ({m['source']})", fill=(235, 235, 235), font=font)
    sheet.save(out / "sheet_materials.png")


if __name__ == "__main__":
    main()
