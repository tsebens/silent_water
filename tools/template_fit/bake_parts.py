# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "scikit-image", "trimesh", "pillow", "networkx"]
# ///
"""Unwrap every scripted part and bake its maps from the image-to-3D mesh (#2262).

    uv run bake_parts.py <template_dir> <model_dir> <out_dir> [--density 256] [--only part ...] [--no-render]

Prepares the source for Blender (the raw mesh moved into the sub frame and made symmetric: the side the art shows,
plus its mirror image, so centre parts bake the same on both sides), then runs bake_parts_bpy.py, which writes for
each part <part>_basecolor.png, _normal.png, _ao.png and _edges.png, <part>.glb, and model_baked.glb. See that script
for what each map is. Needs `blender` on PATH (or BLENDER_BIN). Ends with sheets of the baked model and of each map.
"""
import argparse
import json
import os
import subprocess
from pathlib import Path

import numpy as np
import trimesh

from template_fit import render_sheet


def symmetric_source(template: Path, out: Path) -> None:
    info = json.loads((template / "template.json").read_text())
    raw = trimesh.load(info["source"], force="mesh", process=False)
    sign = np.array([-1.0, 1.0, -1.0]) if info.get("bow_plus_z") else np.ones(3)
    v = (raw.vertices - np.array(info["centre"])) * info["scale"] * sign
    keep_side = v[:, 0] >= 0 if info["kept_side"] == "starboard" else v[:, 0] <= 0
    faces = raw.faces[keep_side[raw.faces].any(1)]                 # a face that straddles the centreline stays, so no gap opens there
    if np.prod(sign) < 0:
        faces = faces[:, ::-1]
    scene = trimesh.Scene()
    for name, flip in (("art_side", 1.0), ("mirrored", -1.0)):
        m = trimesh.Trimesh(v * [flip, 1, 1], faces if flip > 0 else faces[:, ::-1], process=False)
        m.visual = trimesh.visual.TextureVisuals(uv=raw.visual.uv, material=raw.visual.material)
        scene.add_geometry(m, node_name=name, geom_name=name)
    scene.export(out)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("template"); ap.add_argument("model"); ap.add_argument("out")
    ap.add_argument("--density", type=float, default=256.0); ap.add_argument("--only", nargs="*", default=None); ap.add_argument("--no-render", action="store_true")
    ap.add_argument("--kinds", nargs="*", default=None, help="re-bake only these maps (normal, ao, edges)")
    args = ap.parse_args()
    out = Path(args.out); out.mkdir(parents=True, exist_ok=True)
    source = out / "source_symmetric.glb"
    if not source.exists():
        symmetric_source(Path(args.template), source)
    cmd = [os.environ.get("BLENDER_BIN", "blender"), "-b", "--factory-startup", "-P", str(Path(__file__).parent / "bake_parts_bpy.py"), "--",
           str(source), args.model, str(out), "--density", str(args.density)] + (["--only", *args.only] if args.only else []) + (["--kinds", *args.kinds] if args.kinds else [])
    done = subprocess.run(cmd, capture_output=True, text=True)
    (out / "blender.log").write_text(done.stdout + done.stderr)
    if args.kinds and not done.returncode:
        print("re-baked", args.kinds); return
    if done.returncode or not (out / "bake.json").exists():
        raise SystemExit("Blender failed; see " + str(out / "blender.log") + "\n" + (done.stdout + done.stderr)[-3000:])
    print((out / "bake.json").read_text())
    if not args.no_render and not args.only:
        render_sheet(out / "model_baked.glb", out / "sheet_model_baked.png", "Scripted scout with baked base colour and normal maps", None)


if __name__ == "__main__":
    main()
