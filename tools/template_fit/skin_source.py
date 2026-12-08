# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Rig an image-to-3D figure as it is: reduce it, bake its own surface onto the reduced copy, bind it, pose it (#2266).

    uv run skin_source.py <template_dir> <label_points.npz> <rig.json> <out_dir> [--tris 20000] [--map 2048]

The other use of a source mesh (docs/template_fit.md): where an asset only has to bend, not come apart, the mesh
itself is shipped. <template_dir> is the template made from the mesh to ship (it names the source and how it sits in
the crew frame). <label_points.npz> holds points on the surface of its colour-coded twin with the part each belongs
to (pts, label, names): each vertex follows the bone of the nearest point's part, split along a limb by <rig.json>,
which also gives the joints. With `none` in its place the figure is bound by hand: <rig.json> gives each
bone a radius, and each vertex follows the bone whose capsule it is nearest to. Writes suit_rigged.glb, the baked maps, suit.blend and a render of each stress pose.
Needs `blender` on PATH (or BLENDER_BIN).
"""
import argparse
import json
import os
import subprocess
from pathlib import Path


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("template"); ap.add_argument("labels"); ap.add_argument("rig"); ap.add_argument("out")
    ap.add_argument("--tris", type=int, default=20000); ap.add_argument("--map", type=int, default=2048)
    args = ap.parse_args()
    out = Path(args.out); out.mkdir(parents=True, exist_ok=True)
    src = json.loads((Path(args.template) / "template.json").read_text())["source"]
    cmd = [os.environ.get("BLENDER_BIN", "blender"), "-b", "--factory-startup", "-P", str(Path(__file__).parent / "skin_source_bpy.py"), "--",
           src, args.template, args.labels, args.rig, str(out), str(args.tris), str(args.map)]
    done = subprocess.run(cmd, capture_output=True, text=True)
    (out / "blender.log").write_text(done.stdout + done.stderr)
    if done.returncode or "DONE" not in done.stdout:
        raise SystemExit("Blender failed; see " + str(out / "blender.log") + "\n" + (done.stdout + done.stderr)[-3000:])
    print("\n".join(l for l in done.stdout.splitlines() if l.startswith(("REDUCED", "WELDS"))))


if __name__ == "__main__":
    main()
