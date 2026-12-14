"""One command from a structure's kiln program to its baked game asset (#2423).

    python3 tools/structure_kit/structure.py list
    python3 tools/structure_kit/structure.py setup                  install the pinned kiln
    python3 tools/structure_kit/structure.py build <slug>...        model, bake, materials, scene (--all for every one)
    python3 tools/structure_kit/structure.py model <slug>...        the kiln model only, into the work folder (fast)
    python3 tools/structure_kit/structure.py materials <slug>...    rewrite the materials and the scene; no bake
    python3 tools/structure_kit/structure.py review <slug>...       render the asset in Godot to <asset>/review/
    python3 tools/structure_kit/structure.py check [<slug>...]      is every committed asset current? needs no tools

`structures.yaml` beside this file lists the structures and each one's settings; the README's "From program to game
asset" explains them. Work files go to the git-ignored `.asset_work/structures/<slug>/`. Kiln is not committed:
`setup` installs the version the manifest pins into KILN_DIR (default `.asset_work/kiln`).

The steps of `build`, in order:
  model      assemble the program with its kit, run kiln, read the sockets and the triangle report
  prep       join the parts, cull buried faces, bevel a high-poly (bake/prep_bpy.py)
  bake       UVs, normal and AO maps (cadkit's baker), then the wide edge mask (bake/edges_bpy.py)
  materials  one material per palette role named in the manifest, bound to this asset's maps
  scene      the model under a SurfaceMaterialMap, with a Marker3D per socket
  stamp      a hash of what went in, so `check` can tell a stale asset without Blender or kiln
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

import yaml

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
MANIFEST = HERE / "structures.yaml"
LEGACY_KIT = REPO / "tools" / "kiln_kit"
BAKER = REPO / "tools" / "cadkit" / "cadkit" / "blender_bake_bpy.py"
PREP = HERE / "bake" / "prep_bpy.py"
EDGES = HERE / "bake" / "edges_bpy.py"
WORK = REPO / ".asset_work" / "structures"
LOOKS = REPO / "assets" / "palette" / "looks"
ROLES = REPO / "assets" / "palette" / "roles"
MAP_KINDS = ("normal", "ao", "edges")
BAKE_DEFAULTS = {"bevel_m": 0.03, "edge_m": 0.12, "size": 2048, "cage_m": 0.02, "ray_m": 0.08, "weld_m": 0.001,
                 "smooth_deg": 30}

# A look bound to an asset's baked maps (docs/palette.md, MaterialInstance).
LOOK_INSTANCE = """[gd_resource type="ShaderMaterial" script_class="MaterialInstance" load_steps=6 format=3]

[ext_resource type="Texture2D" path="{maps}_normal.png" id="1"]
[ext_resource type="Texture2D" path="{maps}_ao.png" id="2"]
[ext_resource type="Texture2D" path="{maps}_edges.png" id="3"]
[ext_resource type="Material" path="{look}" id="4"]
[ext_resource type="Script" path="res://src/palette/material_instance.gd" id="5"]

[resource]
resource_name = "{name}"
script = ExtResource("5")
parent = ExtResource("4")
overrides = {{
&"ao_map": ExtResource("2"),
&"baked_normal": ExtResource("1"),
&"edge_map": ExtResource("3"){extra}
}}
"""


class Fail(Exception):
    pass


def res(path: Path) -> str:
    return "res://" + path.resolve().relative_to(REPO).as_posix()


def sha(*parts: bytes) -> str:
    h = hashlib.sha256()
    for p in parts:
        h.update(len(p).to_bytes(8, "little"))
        h.update(p)
    return h.hexdigest()[:16]


# ---------------------------------------------------------------- the manifest

class Structure:
    def __init__(self, slug: str, entry: dict, manifest: dict):
        self.slug = slug
        self.program = REPO / entry["program"]
        self.asset = REPO / entry["asset"]
        self.stem = entry.get("stem", slug)
        self.kit = entry.get("kit", "structure_kit")
        self.detail = entry.get("detail")
        self.bake = {**BAKE_DEFAULTS, **manifest.get("defaults", {}).get("bake", {}), **entry.get("bake", {})}
        self.materials = {**manifest.get("defaults", {}).get("materials", {}), **entry.get("materials", {})}
        self.kiln = str(manifest["kiln"])
        self.work = WORK / slug
        unknown = set(self.bake) - set(BAKE_DEFAULTS)
        if unknown:
            raise Fail(f"{slug}: unknown bake settings {sorted(unknown)}")
        if self.kit not in ("structure_kit", "kiln_kit"):
            raise Fail(f"{slug}: kit must be structure_kit or kiln_kit")

    # What a material entry means: where its file is and what to write there.
    def material(self, role: str) -> tuple[Path | None, str]:
        """(file to write or None, res:// path) for the material a role takes."""
        spec = self.materials.get(role)
        if spec is None:
            path = ROLES / f"{role}.tres"
            if not path.exists():
                raise Fail(f"{self.slug}: the model uses role '{role}', which has no entry under materials and no "
                           f"file in assets/palette/roles")
            return None, res(path)
        if "look" in spec:
            out = self.asset / "materials" / f"{spec.get('name', spec['look'])}.tres"
        elif "copy" in spec:
            out = self.asset / "materials" / Path(spec["copy"]).name
        else:
            raise Fail(f"{self.slug}: material for '{role}' needs `look:` or `copy:`")
        return out, res(out)

    def sources(self) -> list[Path]:
        """Every file the model is built from: the program (and what it extends) and its kit."""
        if self.kit == "kiln_kit":
            out, name = [LEGACY_KIT / "kit.js"], self.program
            while True:
                out.append(name)
                m = re.match(r"// kit:extends (\w+)\n", name.read_text())
                if not m:
                    return out
                name = name.with_name(f"{m.group(1)}.kiln.js")
        return [HERE / "kit.js", HERE / "assemble.mjs", self.program]

    def stamps(self) -> dict[str, str]:
        geometry = sha(*(p.read_bytes() for p in self.sources()), PREP.read_bytes(), EDGES.read_bytes(),
                       json.dumps([self.bake, self.kit, self.detail, self.kiln], sort_keys=True).encode())
        templates = []
        for role in sorted(self.materials):
            spec = self.materials[role]
            if "copy" in spec:
                templates.append((REPO / spec["copy"]).read_bytes())
        materials = sha(json.dumps(self.materials, sort_keys=True).encode(), LOOK_INSTANCE.encode(), *templates)
        return {"geometry": geometry, "materials": materials}

    @property
    def report_path(self) -> Path:
        return self.asset / f"{self.stem}.report.json"


def load(slugs: list[str], every: bool = False) -> list[Structure]:
    manifest = yaml.safe_load(MANIFEST.read_text())
    entries = manifest["structures"]
    if every or not slugs:
        slugs = list(entries)
    missing = [s for s in slugs if s not in entries]
    if missing:
        raise Fail(f"not in {MANIFEST.name}: {', '.join(missing)}")
    return [Structure(s, entries[s], manifest) for s in slugs]


# ---------------------------------------------------------------- tools

def kiln_dir() -> Path:
    return Path(os.environ.get("KILN_DIR", REPO / ".asset_work" / "kiln"))


def kiln_bin(want: str) -> Path:
    exe = kiln_dir() / "node_modules" / ".bin" / "kiln"
    pkg = kiln_dir() / "node_modules" / "@instruktlabs" / "kiln" / "package.json"
    if not exe.exists():
        raise Fail(f"kiln is not installed at {kiln_dir()}: run `structure.py setup` (or set KILN_DIR)")
    have = json.loads(pkg.read_text())["version"]
    if have != want:
        raise Fail(f"kiln {have} is installed at {kiln_dir()}; the manifest pins {want}: run `structure.py setup`")
    return exe


def run(cmd: list[str], cwd: Path | None = None, show: tuple[str, ...] = ()) -> str:
    done = subprocess.run(cmd, capture_output=True, text=True, cwd=cwd)
    for line in done.stdout.splitlines():
        if show and line.startswith(show):
            print("   ", line)
    if done.returncode != 0:
        raise Fail(f"{' '.join(cmd[:4])} ... failed:\n{done.stdout[-3000:]}\n{done.stderr[-3000:]}")
    return done.stdout


def blender(script: Path, *args: str) -> None:
    run(["blender", "-b", "--factory-startup", "--python-exit-code", "1", "-P", str(script), "--", *args],
        show=("[prep]", "[bake]", "[edges]"))


def read_glb(path: Path) -> dict:
    data = path.read_bytes()
    return json.loads(data[20:20 + struct.unpack_from("<I", data, 12)[0]])


def metres_per_uv(path: Path) -> float:
    """How many metres one UV unit covers on a baked GLB: the square root of its surface area over its UV area. The
    bake packs every island at one texel density, so one number describes the whole mesh."""
    data = path.read_bytes()
    jlen = struct.unpack_from("<I", data, 12)[0]
    doc, blob = json.loads(data[20:20 + jlen]), data[20 + jlen + 8:]

    def read(i: int) -> list[tuple]:
        a = doc["accessors"][i]
        v = doc["bufferViews"][a["bufferView"]]
        n = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]
        fmt = {5126: "f", 5123: "H", 5125: "I"}[a["componentType"]]
        size = struct.calcsize(fmt) * n
        off, stride = v.get("byteOffset", 0) + a.get("byteOffset", 0), v.get("byteStride") or size
        return [struct.unpack_from(f"<{n}{fmt}", blob, off + k * stride) for k in range(a["count"])]

    area = uv_area = 0.0
    for mesh in doc["meshes"]:
        for prim in mesh["primitives"]:
            pos, uv = read(prim["attributes"]["POSITION"]), read(prim["attributes"]["TEXCOORD_0"])
            idx = [i[0] for i in read(prim["indices"])] if "indices" in prim else list(range(len(pos)))
            for k in range(0, len(idx), 3):
                a, b, c = (pos[idx[k + j]] for j in range(3))
                e, f = [b[j] - a[j] for j in range(3)], [c[j] - a[j] for j in range(3)]
                area += 0.5 * ((e[1] * f[2] - e[2] * f[1]) ** 2 + (e[2] * f[0] - e[0] * f[2]) ** 2
                               + (e[0] * f[1] - e[1] * f[0]) ** 2) ** 0.5
                a, b, c = (uv[idx[k + j]] for j in range(3))
                uv_area += 0.5 * abs((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]))
    if uv_area <= 0.0:
        raise Fail(f"{path.name}: no UV area to measure")
    return (area / uv_area) ** 0.5


def triangles_by_role(js: dict) -> dict[str, int]:
    out: dict[str, int] = {}
    for mesh in js.get("meshes", []):
        for prim in mesh["primitives"]:
            acc = js["accessors"][prim["indices"] if "indices" in prim else prim["attributes"]["POSITION"]]
            role = js["materials"][prim["material"]].get("name", "?") if "material" in prim else "?"
            out[role] = out.get(role, 0) + acc["count"] // 3
    return dict(sorted(out.items()))


# ---------------------------------------------------------------- steps

def legacy_source(program: Path) -> str:
    """A kiln_kit program; a first line `// kit:extends <base>` puts the base in front with its build renamed."""
    text = program.read_text()
    m = re.match(r"// kit:extends (\w+)\n", text)
    if not m:
        return text
    base = legacy_source(program.with_name(f"{m.group(1)}.kiln.js"))
    base = re.sub(r"^const meta\b", f"const meta_{m.group(1)}", base, flags=re.M)
    base = re.sub(r"^function build\(", f"function build_{m.group(1)}(", base, flags=re.M)
    return base + "\n" + text


def step_model(s: Structure, views: bool = False) -> dict:
    """Assemble and run kiln. Leaves model.glb, sockets.json and report.json in the work folder."""
    exe = kiln_bin(s.kiln)
    s.work.mkdir(parents=True, exist_ok=True)
    source, glb = s.work / "program.js", s.work / "model.glb"
    if s.kit == "kiln_kit":
        source.write_text((LEGACY_KIT / "kit.js").read_text() + "\n" + legacy_source(s.program))
    else:
        run(["node", str(HERE / "assemble.mjs"), str(s.program), str(source)])
    cmd = [str(exe), "render", str(source), "--out", str(glb), "--json"]
    if s.detail:
        cmd += ["--detail", s.detail]
    if views:
        cmd += ["--views", str(s.work / "views.png")]
    done = subprocess.run(cmd, capture_output=True, text=True, cwd=s.work)
    try:
        receipt = json.loads(done.stdout)
    except json.JSONDecodeError:
        raise Fail(f"{s.slug}: kiln did not answer:\n{done.stdout[-2000:]}\n{done.stderr[-2000:]}")
    if not receipt.get("ok", True) or not glb.exists():
        raise Fail(f"{s.slug}: kiln refused the program:\n{json.dumps(receipt, indent=1)[:4000]}")
    js = read_glb(glb)
    if s.kit == "kiln_kit":
        socks = []
        for node in js["nodes"]:
            k = node.get("extras", {}).get("kit_socket")
            if k:
                socks.append({"name": k["name"], "kind": k["kind"], "at": [round(v, 4) for v in node.get("translation", [0, 0, 0])],
                              "normal": k["normal"], "size": k["size"]})
        (s.work / "sockets.json").write_text(json.dumps(socks, indent=1) + "\n")
    else:
        run(["node", str(HERE / "sockets.mjs"), str(glb), str(s.work / "sockets.json")])
        socks = json.loads((s.work / "sockets.json").read_text())
    report = {"structure": s.slug, "triangles": receipt["tris"], "triangles_by_role": triangles_by_role(js),
              "bounds_m": {"min": [round(v, 4) for v in receipt["bounds"]["min"]],
                           "max": [round(v, 4) for v in receipt["bounds"]["max"]]},
              "sockets": [k["name"] for k in socks], "warnings": receipt.get("warnings", [])}
    (s.work / "report.json").write_text(json.dumps(report, indent=1) + "\n")
    lo, hi = report["bounds_m"]["min"], report["bounds_m"]["max"]
    print(f"    model: {report['triangles']} triangles, {len(socks)} sockets, "
          f"{hi[0] - lo[0]:.2f} x {hi[1] - lo[1]:.2f} x {hi[2] - lo[2]:.2f} m, {len(report['warnings'])} warnings")
    for w in report["warnings"]:
        print("    warning:", w if isinstance(w, str) else json.dumps(w))
    return report


def step_bake(s: Structure) -> None:
    """Prep and bake. Leaves the game mesh and its three maps in the asset folder."""
    from PIL import Image
    b, prep, maps = s.bake, s.work / "prep", s.work / "maps"
    blender(PREP, str(s.work / "model.glb"), str(prep), s.stem, str(b["bevel_m"]), str(b["weld_m"]))
    blender(BAKER, str(prep / f"{s.stem}_hi.glb"), str(maps), "--low", str(prep / f"{s.stem}.glb"), "--size", str(b["size"]),
            "--edge-radius", str(b["bevel_m"]), "--cage", str(b["cage_m"]), "--ray", str(b["ray_m"]),
            "--smooth-angle", str(b["smooth_deg"]), "--hi-smooth-angle", str(b["smooth_deg"]))
    blender(EDGES, str(prep / f"{s.stem}_hi.glb"), str(maps / f"{s.stem}.glb"), str(maps / f"{s.stem}_edges_wide.png"),
            "--size", str(b["size"]), "--radius", str(b["edge_m"]))
    (s.asset / "maps").mkdir(parents=True, exist_ok=True)
    shutil.copy(maps / f"{s.stem}.glb", s.asset / f"{s.stem}.glb")
    shutil.copy(maps / f"{s.stem}_normal.png", s.asset / "maps" / f"{s.stem}_normal.png")
    # AO and the edge mask are single-channel.
    Image.open(maps / f"{s.stem}_ao.png").convert("L").save(s.asset / "maps" / f"{s.stem}_ao.png", optimize=True)
    Image.open(maps / f"{s.stem}_edges_wide.png").convert("L").save(s.asset / "maps" / f"{s.stem}_edges.png", optimize=True)


def look_shader(look: Path) -> str:
    """The source of the shader a look uses, following a MaterialInstance to its parent."""
    text = look.read_text()
    m = re.search(r'type="Shader" path="res://([^"]+)"', text)
    if m:
        return (REPO / m.group(1)).read_text()
    m = re.search(r'type="Material" path="res://([^"]+)"', text)
    if not m:
        raise Fail(f"{res(look)} names neither a shader nor a parent")
    return look_shader(REPO / m.group(1))


def step_materials(s: Structure, used: list[str]) -> dict[str, str]:
    """Write each role's material where the manifest gives one. Returns role -> res:// path, in the model's order."""
    maps = res(s.asset / "maps" / s.stem)
    (s.asset / "materials").mkdir(parents=True, exist_ok=True)
    out: dict[str, str] = {}
    written: set[Path] = set()
    for role in used:
        path, where = s.material(role)
        out[role] = where
        if path is None or path in written:
            continue
        written.add(path)
        spec = s.materials[role]
        if "look" in spec:
            look = LOOKS / f"{spec['look']}.tres"
            if not look.exists():
                raise Fail(f"{s.slug}: no look {res(look)}")
            extra = ""
            if "repeat_m" in spec:
                # The look tiles its surface textures per UV unit (wear_blend's `tile`): set it so one repeat is
                # `repeat_m` metres on this structure, whatever its size.
                if "uniform float tile" not in look_shader(look):
                    raise Fail(f"{s.slug}: `repeat_m` is for a look whose shader has `tile`; {res(look)} has none")
                tile = metres_per_uv(s.asset / f"{s.stem}.glb") / float(spec["repeat_m"])
                extra = f',\n&"tile": {tile:.1f}'
            path.write_text(LOOK_INSTANCE.format(maps=maps, look=res(look), name=path.stem, extra=extra))
        else:
            # A copy of another asset's wear material, bound to this asset's maps in place of that asset's.
            src = REPO / spec["copy"]
            text = src.read_text()
            theirs = sorted(set(re.findall(r'path="(res://[^"]+?)_(?:normal|ao|edges)\.png"', text)), key=len)
            theirs = [t for t in theirs if "/maps/" in t]
            if len(theirs) != 1:
                raise Fail(f"{s.slug}: {spec['copy']} does not bind exactly one asset's baked maps")
            path.write_text(text.replace(theirs[0], maps))
    for stale in sorted(set((s.asset / "materials").glob("*.tres")) - written):
        print(f"    note: {res(stale)} is not written by the manifest")
    return out


def marker_transform(k: dict) -> str:
    """A marker's basis: +Z along the socket's normal, +Y up (a socket on a roof keeps the model's axes)."""
    nx, ny, nz = k["normal"]
    flat = (nx * nx + nz * nz) ** 0.5
    z = [nx / flat, 0, nz / flat] if flat > 1e-6 and abs(ny) < 1e-6 else [0, 0, 1]
    x, y = [z[2], 0, -z[0]], [0, 1, 0]
    num = lambda v: str(round(v, 4) + 0.0).removesuffix(".0")
    return ", ".join(num(v) for v in [x[0], y[0], z[0], x[1], y[1], z[1], x[2], y[2], z[2], *k["position"]])


def step_scene(s: Structure, mats: dict[str, str], socks: list[dict]) -> None:
    ext = ['[ext_resource type="Script" path="res://src/lab/surface_material_map.gd" id="1"]',
           f'[ext_resource type="PackedScene" path="{res(s.asset / (s.stem + ".glb"))}" id="2"]']
    ids: dict[str, int] = {}
    entries = []
    for role, path in mats.items():
        if path not in ids:
            ids[path] = len(ext) + 1
            ext.append(f'[ext_resource type="Material" path="{path}" id="{ids[path]}"]')
        entries.append(f'&"{role}": ExtResource("{ids[path]}")')
    root = "".join(p.capitalize() for p in s.stem.split("_"))
    lines = [f"[gd_scene load_steps={len(ext) + 1} format=3]", "", *ext, "", f'[node name="{root}" type="Node3D"]',
             'script = ExtResource("1")', "materials = Dictionary[StringName, Material]({", ",\n".join(entries), "})", "",
             '[node name="Model" parent="." instance=ExtResource("2")]', ""]
    if s.kit == "structure_kit":
        # The baker joins the model into one mesh and drops its empty nodes, so the sockets are put back as markers.
        lines += ['[node name="Sockets" type="Node3D" parent="."]', ""]
        for k in socks:
            lines += [f'[node name="{k["name"]}" type="Marker3D" parent="Sockets"]',
                      f"transform = Transform3D({marker_transform(k)})",
                      f'metadata/kind = &"{k["kind"]}"', f'metadata/id = &"{k["id"]}"']
            if k.get("size"):
                lines.append(f'metadata/size = Vector2({k["size"][0]}, {k["size"][1]})')
            if k.get("live") is not None:
                lines.append(f'metadata/live = {"true" if k["live"] else "false"}')
            for key in ("gauge",):
                if k.get(key):
                    lines.append(f'metadata/{key} = &"{k[key]}"')
            for key in ("rise", "rungs"):
                if k.get(key):
                    lines.append(f"metadata/{key} = {k[key]}")
            lines.append("")
    (s.asset / f"{s.stem}.tscn").write_text("\n".join(lines))


def finish(s: Structure, report: dict) -> None:
    """Materials, scene, sockets and the stamped report, from the work folder's model outputs."""
    socks = json.loads((s.work / "sockets.json").read_text())
    mats = step_materials(s, list(report["triangles_by_role"]))
    step_scene(s, mats, socks)
    shutil.copy(s.work / "sockets.json", s.asset / f"{s.stem}.sockets.json")
    report = {**report, "structure": s.slug, "stamp": s.stamps()}
    s.report_path.write_text(json.dumps(report, indent=1) + "\n")
    print(f"    wrote {res(s.asset / (s.stem + '.tscn'))}")


# ---------------------------------------------------------------- commands

def cmd_list(a) -> int:
    for s in load([], True):
        state = ", ".join(problems(s)) or "current"
        print(f"{s.slug:28} {s.kit:13} {res(s.asset)}  [{state}]")
    return 0


def cmd_setup(a) -> int:
    want = str(yaml.safe_load(MANIFEST.read_text())["kiln"])
    kiln_dir().mkdir(parents=True, exist_ok=True)
    run(["npm", "install", "--prefix", str(kiln_dir()), f"@instruktlabs/kiln@{want}"])
    print(f"kiln {want} at {kiln_dir()}")
    return 0


def cmd_model(a) -> int:
    for s in load(a.slugs, a.all):
        print(s.slug)
        step_model(s, views=a.views)
        print(f"    in {s.work}")
    return 0


def cmd_build(a) -> int:
    for s in load(a.slugs, a.all):
        print(s.slug)
        report = step_model(s)
        step_bake(s)
        finish(s, report)
    print("now: godot --headless --path . --import")
    return 0


def cmd_materials(a) -> int:
    for s in load(a.slugs, a.all):
        print(s.slug)
        if not s.report_path.exists():
            raise Fail(f"{s.slug}: not built yet")
        old = json.loads(s.report_path.read_text())
        geometry = old.get("stamp", {}).get("geometry")
        socks = json.loads((s.asset / f"{s.stem}.sockets.json").read_text())
        mats = step_materials(s, list(old["triangles_by_role"]))
        step_scene(s, mats, socks)
        # The geometry stamp stays what the last bake recorded: this step does not make the model current.
        old["stamp"] = {"geometry": geometry, "materials": s.stamps()["materials"]}
        s.report_path.write_text(json.dumps(old, indent=1) + "\n")
        print(f"    wrote {res(s.asset / (s.stem + '.tscn'))}")
    return 0


def default_cameras(report: dict) -> list[dict]:
    lo, hi = report["bounds_m"]["min"], report["bounds_m"]["max"]
    mid = [(lo[i] + hi[i]) / 2 for i in range(3)]
    mid[1] = max(mid[1], 0.0)
    r = max(hi[0] - lo[0], hi[2] - lo[2], hi[1] - max(lo[1], 0.0)) * 0.85 + 2.0
    out = []
    for name, dx, dz in (("front_east", 0.75, -1.0), ("front_west", -0.75, -1.0), ("back_east", 0.75, 1.0), ("back_west", -0.75, 1.0)):
        out.append({"name": name, "pos": [round(mid[0] + dx * r, 2), round(mid[1] + 0.45 * r, 2), round(mid[2] + dz * r, 2)],
                    "look_at": [round(v, 2) for v in mid], "fov": 40, "light": "sea", "reach": 100})
    return out


def cmd_review(a) -> int:
    from PIL import Image
    for s in load(a.slugs, a.all):
        print(s.slug)
        cams = s.asset / "cameras.json"
        if not cams.exists():
            cams.write_text(json.dumps(default_cameras(json.loads(s.report_path.read_text())), indent=1) + "\n")
            print(f"    wrote default cameras to {res(cams)}: edit them to frame the asset")
        shots = s.work / "shots"
        shutil.rmtree(shots, ignore_errors=True)
        godot = ["godot", "--path", str(REPO), "--rendering-driver", "vulkan", "res://tests/scene_shot.tscn", "--",
                 res(s.asset / f"{s.stem}.tscn"), str(shots), str(cams), "--seabed"]
        done = subprocess.run(["timeout", "300", "xvfb-run", "-a", *godot], capture_output=True, text=True)
        names = [c["name"] for c in json.loads(cams.read_text())]
        got = [shots / f"{n}.png" for n in names if (shots / f"{n}.png").exists()]
        if len(got) != len(names):
            raise Fail(f"{s.slug}: Godot rendered {len(got)} of {len(names)} cameras:\n{done.stdout[-1500:]}")
        tiles = [Image.open(p).convert("RGB") for p in got]
        w, h = tiles[0].size
        cols = 2 if len(tiles) > 1 else 1
        rows = (len(tiles) + cols - 1) // cols
        sheet = Image.new("RGB", (cols * w, rows * h))
        for i, t in enumerate(tiles):
            sheet.paste(t, ((i % cols) * w, (i // cols) * h))
        (s.asset / "review").mkdir(exist_ok=True)
        (s.asset / "review" / ".gdignore").touch()   # review sheets are not game assets: Godot leaves them alone
        out = s.asset / "review" / f"{s.stem}_review.jpg"
        if sheet.width > 1920:
            sheet = sheet.resize((1920, sheet.height * 1920 // sheet.width), Image.LANCZOS)
        sheet.save(out, quality=88)
        print(f"    wrote {res(out)}")
    return 0


def problems(s: Structure) -> list[str]:
    """What is wrong with a committed asset, in words; empty when it is current."""
    if not s.report_path.exists():
        return ["not built"]
    out = []
    report = json.loads(s.report_path.read_text())
    want, have = s.stamps(), report.get("stamp") or {}
    if have.get("geometry") != want["geometry"]:
        out.append("model or bake settings changed since the bake (run build)")
    elif have.get("materials") != want["materials"]:
        out.append("materials changed (run materials)")
    files = [s.asset / f"{s.stem}.glb", s.asset / f"{s.stem}.tscn", s.asset / f"{s.stem}.sockets.json",
             *(s.asset / "maps" / f"{s.stem}_{k}.png" for k in MAP_KINDS)]
    for role in report["triangles_by_role"]:
        try:
            path, _ = s.material(role)
        except Fail as e:
            out.append(str(e))
            continue
        if path:
            files.append(path)
    out += [f"missing {res(f)}" for f in files if not f.exists()]
    # Every file a written material or the scene names must exist: a texture moved elsewhere breaks a copy silently.
    for f in [f for f in files if f.suffix in (".tres", ".tscn") and f.exists()]:
        for ref in re.findall(r'path="res://([^"]+)"', f.read_text()):
            if not (REPO / ref).exists():
                out.append(f"{res(f)} names res://{ref}, which does not exist")
    return out


def cmd_check(a) -> int:
    bad = 0
    for s in load(a.slugs, True):
        found = problems(s)
        print(f"{'FAIL' if found else 'ok  '}  {s.slug}" + "".join(f"\n      {p}" for p in found))
        bad += bool(found)
    return 1 if bad else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name, fn in (("list", cmd_list), ("setup", cmd_setup), ("build", cmd_build), ("model", cmd_model),
                     ("materials", cmd_materials), ("review", cmd_review), ("check", cmd_check)):
        p = sub.add_parser(name)
        p.set_defaults(fn=fn)
        if name not in ("list", "setup"):
            p.add_argument("slugs", nargs="*")
            p.add_argument("--all", action="store_true")
        if name == "model":
            p.add_argument("--views", action="store_true", help="also write kiln's contact sheet")
    a = ap.parse_args()
    if a.cmd in ("build", "model", "materials", "review") and not a.slugs and not a.all:
        ap.error("name the structures, or pass --all")
    try:
        return a.fn(a)
    except Fail as e:
        print(f"error: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
