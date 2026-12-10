"""Bake the cliff's maps (#2302) with cadkit's bake script, at a cliff's scale.

    python bake_cliff.py <dir from cliff4.py> [map size, default 4096]

Unwraps `cliff.glb` (rewritten with UVs and tangents, vertex colours kept) and writes beside it the same three maps as a
baked cadkit asset (`docs/asset_process.md`, 8.3): `cliff_ao.png`, `cliff_normal.png` and `cliff_edges.png`.

The bake source is `cliff_hi.glb` if the folder has one, else the game mesh itself. A 180 m face on one 4096 px map
gets about 10 px per metre, so the maps carry what is 0.3 m and larger: contact shadow in the joints and under
overhangs (AO), and whatever surface relief a detailed source adds (normal). Edge bevels are 0.1 to 0.3 m wide, too
fine for that density (they bake to broken lines), so they stay in the mesh and their wear stays in `COLOR_0`.
Needs `blender` on PATH (or `ASSET_BLENDER_BIN`).
"""
import os, shutil, subprocess, sys, tempfile, time
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "cadkit" / "cadkit" / "blender_bake_bpy.py"
# both meshes stay flat-faced; distances are metres where a cadkit part works in millimetres
SCALE = ["--cage", "0.05", "--ray", "1.5", "--edge-radius", "0.3", "--edge-gain", "6", "--hi-smooth-angle", "1",
         "--smooth-angle", "1", "--samples", "16", "--keep-colors"]


def bake(src: Path, size: int = 4096) -> None:
    blender = shutil.which(os.environ.get("ASSET_BLENDER_BIN") or "blender")
    if not blender:
        sys.exit("Blender not found: install Blender 4.5 LTS or set ASSET_BLENDER_BIN")
    t0 = time.time()
    with tempfile.TemporaryDirectory() as tmp:
        hi = src / "cliff_hi.glb"
        if not hi.is_file():
            hi = Path(tmp) / "source.glb"
            shutil.copyfile(src / "cliff.glb", hi)
        out = Path(tmp) / "out"
        cmd = [blender, "-b", "--factory-startup", "-P", str(SCRIPT), "--", str(hi), str(out),
               "--low", str(src / "cliff.glb"), "--size", str(size), *SCALE]
        p = subprocess.run(cmd, capture_output=True, text=True)
        made = [out / n for n in ("cliff.glb", "cliff_normal.png", "cliff_ao.png", "cliff_edges.png")]
        if p.returncode != 0 or not all(m.is_file() for m in made):
            sys.exit("bake failed:\n" + "\n".join((p.stdout + p.stderr).strip().splitlines()[-15:]))
        for m in made:
            shutil.copyfile(m, src / m.name)
    print("\n".join(l for l in p.stdout.splitlines() if l.startswith("[bake]")))
    print(f"baked {size} px maps in {time.time() - t0:.0f}s")


if __name__ == "__main__":
    bake(Path(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else 4096)
