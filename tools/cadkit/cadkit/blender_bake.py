"""The Blender stage of the bake: normal, AO and convex-edge maps baked from the filleted high-poly onto the game mesh.

`bake_maps(glb, high)` runs `blender_bake_bpy.py` headless (native Blender, or Docker with the asset pipeline's image) in a
work folder under `.asset_work/bake/`, then puts beside the game GLB:

    <stem>_normal.png   tangent-space normal map
    <stem>_ao.png       ambient occlusion
    <stem>_edges.png    convex-edge mask (Bevel node times short-range AO)

each with the Godot `.import` that freezes how it loads (normal map as a normal map, masks as lossless data), and rewrites
the game GLB with the UVs the maps use. Runner choice follows the asset pipeline: `ASSET_BLENDER_RUNNER` = native | docker |
auto, `ASSET_BLENDER_BIN` for a native binary, `ASSET_BLENDER_IMAGE` for the Docker image.
"""
from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
from dataclasses import dataclass
from pathlib import Path

import yaml

from cadkit import drift, library

KINDS = ("normal", "ao", "edges")
SCRIPT = Path(__file__).resolve().parent / "blender_bake_bpy.py"
RUNNER_ENV, BIN_ENV, IMAGE_ENV = "ASSET_BLENDER_RUNNER", "ASSET_BLENDER_BIN", "ASSET_BLENDER_IMAGE"
IMAGE_REPO = "silent-water/blender-cleanup"
CONTAINER_ROOT = "/work"
TIMEOUT_S = 1800


class BlenderUnavailable(RuntimeError):
    pass


@dataclass
class Runner:
    kind: str       # "native" or "docker"
    exe: str        # the blender binary, or the docker client
    image: str = ""


def _image() -> str:
    if os.environ.get(IMAGE_ENV):
        return os.environ[IMAGE_ENV]
    versions = library.REPO / "tools" / "asset_pipeline" / "versions.yaml"
    return f"{IMAGE_REPO}:{yaml.safe_load(versions.read_text())['blender']['version']}"


def _docker_up(exe: str) -> bool:
    try:
        return subprocess.run([exe, "info"], capture_output=True, timeout=30).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def resolve_runner() -> Runner:
    """Native Blender ($ASSET_BLENDER_BIN, else `blender` on PATH) or Docker, as $ASSET_BLENDER_RUNNER says (default auto:
    native first)."""
    mode = (os.environ.get(RUNNER_ENV) or "auto").strip().lower()
    if mode not in ("native", "docker", "auto"):
        raise ValueError(f"{RUNNER_ENV} must be native, docker or auto, not {mode!r}")
    if mode in ("native", "auto"):
        found = shutil.which(os.environ.get(BIN_ENV) or "blender")
        if found:
            return Runner("native", found)
        if mode == "native":
            raise BlenderUnavailable(f"Blender not found: install Blender 4.5 LTS or set {BIN_ENV} to its full path")
    docker = shutil.which("docker")
    if docker and _docker_up(docker):
        return Runner("docker", docker, _image())
    raise BlenderUnavailable(f"Blender not found: install Blender 4.5 LTS, set {BIN_ENV}, or start Docker and run "
                             "`asset blender-image build`")


def available() -> bool:
    """True when a runner resolves and, for Docker, its image is present."""
    try:
        r = resolve_runner()
    except (BlenderUnavailable, ValueError):
        return False
    if r.kind == "native":
        return True
    try:
        return subprocess.run([r.exe, "image", "inspect", r.image], capture_output=True, timeout=30).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def command(runner: Runner, root: Path, work: Path, hi: Path, low: Path, extra: list[str] | None = None) -> list[str]:
    """The Blender command line. Docker mounts the repo root, so `work` must be inside it."""
    tail = list(extra or [])
    if runner.kind == "docker":
        def rel(p: Path) -> str:
            return f"{CONTAINER_ROOT}/{Path(os.path.abspath(p)).relative_to(os.path.abspath(root)).as_posix()}"
        user = ["--user", f"{os.getuid()}:{os.getgid()}"] if hasattr(os, "getuid") else []
        return [runner.exe, "run", "--rm", *user, "-v", f"{os.path.abspath(root)}:{CONTAINER_ROOT}", "-w", CONTAINER_ROOT,
                runner.image, "-b", "--factory-startup", "-P", rel(SCRIPT), "--", rel(hi), rel(work), "--low", rel(low), *tail]
    return [runner.exe, "-b", "--factory-startup", "-P", str(SCRIPT), "--", str(hi), str(work), "--low", str(low), *tail]


def run_blender(cmd: list[str]) -> str:
    """Run a Blender command; returns its stdout. Raises RuntimeError with the tail of the output on failure."""
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=TIMEOUT_S)
    except subprocess.TimeoutExpired as e:
        raise RuntimeError(f"Blender bake timed out after {TIMEOUT_S}s") from e
    if p.returncode != 0:
        tail = "\n".join((p.stdout + p.stderr).strip().splitlines()[-12:])
        raise RuntimeError(f"Blender bake failed (exit {p.returncode}):\n{tail}")
    return p.stdout


def write_import(png: Path, normal: bool) -> None:
    """Freeze how Godot imports a baked map. Written only if the file is not there yet: Godot owns it after its first import."""
    imp = Path(str(png) + ".import")
    if imp.exists():
        return
    params = "compress/mode=2\ncompress/normal_map=1\n" if normal else "compress/mode=0\ncompress/normal_map=2\n"
    imp.write_text('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[deps]\n\n'
                   f'source_file="{library.res(png)}"\n\n[params]\n\n{params}mipmaps/generate=true\n')


def bake_maps(glb: Path, high: Path, work: Path | None = None, runner: Runner | None = None,
              root: Path | None = None, extra: list[str] | None = None) -> list[Path]:
    """Bake the three maps for the game GLB `glb` from the high-poly `high`. The maps (and a GLB with UVs) are written
    beside `glb`; returns the map paths. Work happens in a folder under `.asset_work/bake/` (inside the repo, so Docker
    can mount it), which is removed afterwards. `extra` is more arguments for the bake script
    (blender_bake_bpy.py), e.g. a wider, softer edge mask for a large part."""
    runner = runner or resolve_runner()
    root = root or library.REPO
    base = work or (root / ".asset_work" / "bake" / "_run")
    base.mkdir(parents=True, exist_ok=True)
    tmp = Path(tempfile.mkdtemp(prefix=f"{glb.stem}-", dir=base))
    try:
        low = tmp / glb.name
        shutil.copyfile(glb, low)
        hi = tmp / high.name
        shutil.copyfile(high, hi)
        out = tmp / "out"
        out.mkdir()
        run_blender(command(runner, root, out, hi, low, extra))
        maps = [out / f"{glb.stem}_{k}.png" for k in KINDS]
        missing = [m.name for m in maps if not m.is_file()]
        if missing or not (out / glb.name).is_file():
            raise RuntimeError(f"Blender bake wrote no {', '.join(missing) or glb.name}")
        shutil.copyfile(out / glb.name, glb)
        dests = []
        for k, m in zip(KINDS, maps):
            dest = glb.parent / m.name
            shutil.copyfile(m, dest)
            write_import(dest, normal=(k == "normal"))
            drift.stamp_map(dest, glb)
            library.note(dest)
            dests.append(dest)
        return dests
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def pack_wear_map(glb: Path) -> Path:
    """Pack a part's baked occlusion and edge maps into `<stem>_wear.png` (R occlusion, G convex edges): the one map a
    look on the edge-wear paint shader reads (the coats in assets/palette/looks). Call it after `bake_maps`."""
    from PIL import Image
    ao = Image.open(glb.with_name(f"{glb.stem}_ao.png")).convert("L")
    edges = Image.open(glb.with_name(f"{glb.stem}_edges.png")).convert("L")
    dest = glb.with_name(f"{glb.stem}_wear.png")
    Image.merge("RGB", (ao, edges, Image.new("L", ao.size, 0))).save(dest, optimize=True)
    write_import(dest, normal=False)
    drift.stamp_map(dest, glb)
    library.note(dest)
    return dest


def set_looks(glb: Path, looks: dict[str, str]) -> Path:
    """Name the look each role takes on this part, e.g. {"hull_metal": "coat_grey"}: written to `<stem>_looks.json`,
    which the import reads before the role's own look (VertexColorFix.part_look). A look is a file in
    assets/palette/looks; a coat look also needs `pack_wear_map`."""
    import json
    for role, look in looks.items():
        if not (library.REPO / "assets/palette/looks" / f"{look}.tres").is_file():
            raise ValueError(f"{glb.name}: no look called {look!r} in assets/palette/looks (for role {role!r})")
    dest = glb.with_name(f"{glb.stem}_looks.json")
    dest.write_text(json.dumps(looks, indent=1, sort_keys=True) + "\n")
    library.note(dest)
    return dest
