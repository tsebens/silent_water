"""The local half of the Tripo route: python run.py <settings.json> <work_dir> [from_step]

<work_dir>/dl holds Tripo's rigged.glb and textured.glb (tripo.py). Runs steps 3 to 9 of docs/tripo_route.md in
<work_dir> and writes the game model and its five maps into the asset's folder. Needs Blender 4.5, uv, and XATLAS_SITE
(the folder with xatlas and numpy for Blender's Python). from_step (3 to 9) resumes a run."""
import json, os, shutil, subprocess, sys

here = os.path.dirname(os.path.abspath(__file__)); repo = os.path.dirname(os.path.dirname(here))
settings = os.path.abspath(sys.argv[1]); cfg = json.load(open(settings)); work = os.path.abspath(sys.argv[2])
start = int(sys.argv[3]) if len(sys.argv) > 3 else 3
dest = os.path.join(repo, cfg["folder"]); maps = os.path.join(dest, "maps"); stem = os.path.join(maps, cfg["slug"])
os.makedirs(maps, exist_ok=True)
names = ["mask_a", "mask_b", "normal", "ao", "edges"]; map_files = [f"{stem}_{n}.png" for n in names]

def blender(script: str, *args: object) -> str:
    out = subprocess.run(["blender", "-b", "--factory-startup", "-P", os.path.join(here, script), "--", *map(str, args)],
                         capture_output=True, text=True)
    if out.returncode or "Traceback" in out.stdout + out.stderr: sys.exit(script + " failed:\n" + (out.stdout + out.stderr)[-3000:])
    return out.stdout

def python(script: str, *args: object) -> str:
    out = subprocess.run(["uv", "run", "-q", "--no-project", "--with", "numpy", "--with", "pillow", "--with", "scipy", "python",
                          os.path.join(here, script), *map(str, args)], capture_output=True, text=True)
    if out.returncode: sys.exit(script + " failed:\n" + out.stderr[-3000:])
    return out.stdout

def step(n: int, what: str) -> bool:
    if n >= start: print(f"step {n}: {what}", flush=True)
    return n >= start

if step(3, "decimate, unwrap, bake normals"):
    log = blender("decimate_bake_bpy.py", f"{work}/dl/rigged.glb", work, cfg["triangles"], 4096, "xatlas")
    print("  " + "\n  ".join(l for l in log.splitlines() if l.startswith(("TOTAL", "XATLAS", "UVSTATS"))))
if step(4, "bake the painted textures across"):
    blender("texture_bake_bpy.py", f"{work}/dl/textured.glb", f"{work}/low.glb", work, 4096)
if step(5, "split the colour into role masks"):
    print("  " + python("masks.py", f"{work}/low_textured.glb", f"{work}/basecolor.png", work, 2048, settings).replace("\n", "\n  "))
if step(6, "bake occlusion and edges"):
    w = cfg["wear_bake"]
    blender("wear_bake_bpy.py", f"{work}/dl/rigged.glb", f"{work}/low.glb", work, 2048, w["radius"], w["gain"], w["crease"], w["samples"])
if step(7, "install the maps, reserve the rubber patch"):
    python("resize.py", f"{work}/normal.png", f"{work}/normal_2048.png", 2048)
    for n, f in zip(names, map_files): shutil.copy(f"{work}/{'normal_2048' if n == 'normal' else n}.png", f)
    cap = python("cap_texels.py", f"{work}/low_textured.glb", *map_files).split(); open(f"{work}/cap_uv.txt", "w").write(" ".join(cap[1:4]))
if step(8, "export in the game's frame, with caps and gaiters"):
    extra = []
    if cfg.get("caps") or cfg.get("gaiters"):
        extra = [",".join(map(str, cfg.get("caps", []))) or "-", *open(f"{work}/cap_uv.txt").read().split()]
        if cfg.get("gaiters"): extra.append(",".join(f"{k}:{v}" for k, v in cfg["gaiters"].items()))
    log = blender("export_game_bpy.py", f"{work}/low_textured.glb", f"{work}/game.glb", cfg["height"], *extra)
    print("  " + "\n  ".join(l for l in log.splitlines() if l.startswith(("CAPPED", "GAITER", "BOUNDS"))))
if step(9, "bind plates rigid, rubber soft"):
    print("  " + python("rebind.py", f"{work}/game.glb", os.path.join(dest, cfg["slug"] + ".glb"), map_files[0], settings).replace("\n", "\n  "))
print("done:", dest)
