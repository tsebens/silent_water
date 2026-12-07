# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Unwrap every scripted part and bake its wear maps (#2262).

    uv run bake_parts.py <model_dir> <out_dir> [--density 256] [--only part ...] [--kinds ao edges]

Runs bake_parts_bpy.py in Blender, which writes for each part <part>_ao.png and <part>_edges.png, <part>.glb, and
model_baked.glb. See that script for what each map is. Needs `blender` on PATH (or BLENDER_BIN).
"""
import argparse
import os
import subprocess
from pathlib import Path



def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("model"); ap.add_argument("out")
    ap.add_argument("--density", type=float, default=256.0); ap.add_argument("--only", nargs="*", default=None)
    ap.add_argument("--kinds", nargs="*", default=None, help="re-bake only these maps (ao, edges)")
    args = ap.parse_args()
    out = Path(args.out); out.mkdir(parents=True, exist_ok=True)
    cmd = [os.environ.get("BLENDER_BIN", "blender"), "-b", "--factory-startup", "-P", str(Path(__file__).parent / "bake_parts_bpy.py"), "--",
           args.model, str(out), "--density", str(args.density)] + (["--only", *args.only] if args.only else []) + (["--kinds", *args.kinds] if args.kinds else [])
    done = subprocess.run(cmd, capture_output=True, text=True)
    (out / "blender.log").write_text(done.stdout + done.stderr)
    if args.kinds and not done.returncode:
        print("re-baked", args.kinds); return
    if done.returncode or not (out / "bake.json").exists():
        raise SystemExit("Blender failed; see " + str(out / "blender.log") + "\n" + (done.stdout + done.stderr)[-3000:])
    print((out / "bake.json").read_text())


if __name__ == "__main__":
    main()
