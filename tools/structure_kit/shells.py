#!/usr/bin/env python3
"""Station shells (M32.7, #2324): one parametric kiln program per structure kind, swept over a range of numbers for
Tristan to choose from, and the shells he keeps written as models and structure definitions for the generator.

    python3 tools/structure_kit/shells.py sweep [kind ...]   # contact sheets of each kind's variants
    python3 tools/structure_kit/shells.py build [shell ...]  # the kept shells: models, definitions, the library
    python3 tools/structure_kit/shells.py check              # is every kept shell's model current?

The programs and their sweeps are in `shells/` (`<kind>.kiln.js`, `<kind>_variants.json`); the kept shells are
listed in `shells/shells.yaml`. `build` writes, per shell, `assets/models/facilities/station_shells/<id>/<id>.glb`
(the kiln model: plain palette roles, no bake yet) and `<id>.station.json` (footprint, support, interior and sockets
on the 0.5 m grid, and the stamp), then runs `tools/station_shells.gd`, which makes them the library's structures,
and `tools/station_fit.gd --write` for the fit table. `check` needs neither kiln nor Godot.

A shell program keeps to the frame of `structure.py` (metres, x east, y up, the front toward -z) and adds
`root.userData.station`: kind, support, footprint {x0, x1, z0, z1} centred on the origin, levels, overhang (m of the
depth over the drop, for a cantilever) and site_tags. It stops at its floor: stilts and struts are the site's.
"""
from __future__ import annotations

import argparse
import json
import math
import subprocess
import sys
from pathlib import Path

import yaml

sys.path.insert(0, str(Path(__file__).resolve().parent))
import structure  # noqa: E402  (kiln_bin, read_glb, run, sha, Fail)

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
SHELLS = HERE / "shells"
MANIFEST = SHELLS / "shells.yaml"
ASSETS = REPO / "assets" / "models" / "facilities" / "station_shells"
WORK = REPO / ".asset_work" / "shells"
GRID = 0.5
FACING = {"south": 0, "east": 1, "north": 2, "west": 3}    # StructureSocket: FRONT, RIGHT, BACK, LEFT
KINDS = {"tunnel": "tunnel", "window": "window", "collar": "collar", "gland": "gland", "door": "door"}


def kiln_version() -> str:
    return str(yaml.safe_load((HERE / "structures.yaml").read_text())["kiln"])


def manifest() -> dict:
    return yaml.safe_load(MANIFEST.read_text()) or {}


def stamp(entry: dict) -> str:
    program = SHELLS / f"{entry['program']}.kiln.js"
    return structure.sha(program.read_bytes(), (HERE / "kit.js").read_bytes(), (HERE / "assemble.mjs").read_bytes(),
                         json.dumps(entry.get("params", {}), sort_keys=True).encode(), kiln_version().encode(),
                         Path(__file__).read_bytes())


def model(program: Path, params: dict, glb: Path) -> dict:
    """Builds one shell with kiln; returns the GLB's kit and station records."""
    exe = structure.kiln_bin(kiln_version())
    WORK.mkdir(parents=True, exist_ok=True)
    source = WORK / f"{program.stem.removesuffix('.kiln')}.js"
    structure.run(["node", str(HERE / "assemble.mjs"), str(program), str(source)])
    cmd = [str(exe), "render", str(source), "--out", str(glb), "--json"]
    for k, v in params.items():
        cmd += ["--param", f"{k}={str(v).lower() if isinstance(v, bool) else v}"]
    done = subprocess.run(cmd, capture_output=True, text=True, cwd=structure.kiln_dir())
    receipt = json.loads(done.stdout or "{}")
    if not receipt.get("ok", True) or not glb.exists():
        raise structure.Fail(f"{glb.stem}: kiln refused the program:\n{json.dumps(receipt, indent=1)[:3000]}")
    js = structure.read_glb(glb)
    for node in js["nodes"]:
        extras = node.get("extras", {})
        if "kit" in extras and "station" in extras:
            return {"kit": extras["kit"], "station": extras["station"], "tris": receipt.get("tris")}
    raise structure.Fail(f"{glb.stem}: the model carries no kit report or station record")


def cells(m: float, what: str) -> int:
    c = m / GRID
    if abs(c - round(c)) > 1e-3:
        raise structure.Fail(f"{what} is {m} m, off the {GRID} m grid")
    return round(c)


def definition(shell: str, entry: dict, rec: dict) -> dict:
    """The structure definition, as StructureDef's fields, from a model's kit and station records."""
    st, kit = rec["station"], rec["kit"]
    fp = st["footprint"]
    if abs(fp["x0"] + fp["x1"]) > 1e-6 or abs(fp["z0"] + fp["z1"]) > 1e-6:
        raise structure.Fail(f"{shell}: the footprint is not centred on the origin: {fp}")
    size = [cells(fp["x1"] - fp["x0"], f"{shell} width"), cells(fp["z1"] - fp["z0"], f"{shell} depth")]
    envs = kit.get("envelopes", [])
    if len(envs) != st["levels"]:
        raise structure.Fail(f"{shell}: {len(envs)} envelope boxes for {st['levels']} levels")
    e = envs[0]
    x0, x1 = math.ceil((e["x0"] - fp["x0"]) / GRID - 1e-6), math.floor((e["x1"] - fp["x0"]) / GRID + 1e-6)
    z0, z1 = math.ceil((e["z0"] - fp["z0"]) / GRID - 1e-6), math.floor((e["z1"] - fp["z0"]) / GRID + 1e-6)
    level_h = min(v["y1"] - v["y0"] for v in envs)
    floor_h = (envs[-1]["y1"] - envs[0]["y0"]) / len(envs) if len(envs) > 1 else level_h
    sockets = []
    for k in kit.get("sockets", []):
        kind = KINDS.get(k["kind"])
        side = k.get("side")
        if kind is None or (side not in FACING and kind != "collar"):
            continue
        x, y, z = k["position"]
        facing = FACING.get(side, 0) if kind != "collar" else 0
        cx = min(max(round((x - fp["x0"]) / GRID), 0), size[0])
        cz = min(max(round((z - fp["z0"]) / GRID), 0), size[1])
        cell = {0: [cx, 0], 1: [size[0], cz], 2: [cx, size[1]], 3: [0, cz]}[facing]
        level = max(0, min(st["levels"] - 1, int((y - envs[0]["y0"]) // floor_h))) if kind != "collar" else 0
        sockets.append({"id": k["id"], "kind": kind, "cell": cell, "facing": facing, "level": level})
    return {
        "id": shell, "kind": st["kind"], "size_cells": size, "levels": st["levels"], "support": st["support"],
        "overhang_cells": cells(st.get("overhang", 0) if st["support"] == "cantilever" else 0, f"{shell} overhang"),
        "stilt_max_m": float(entry.get("stilt_max_m", 8.0)),
        "site_tags": entry.get("site_tags", st.get("site_tags", [])),
        "interior": [x0, z0, x1 - x0, z1 - z0], "level_height_m": round(level_h, 3), "sockets": sockets,
    }


def cmd_sweep(a) -> int:
    kinds = a.kinds or sorted(p.name.removesuffix("_variants.json") for p in SHELLS.glob("*_variants.json"))
    for kind in kinds:
        out = WORK / "sweeps" / kind
        structure.run(["node", str(HERE / "sweep.mjs"), str(SHELLS / f"{kind}.kiln.js"),
                       str(SHELLS / f"{kind}_variants.json"), str(structure.kiln_dir()), str(out)])
        print(f"{kind}: {out / 'sheet.jpg'}")
    return 0


def cmd_build(a) -> int:
    shells = manifest().get("shells", {})
    for shell in a.shells or list(shells):
        entry = shells[shell]
        folder = ASSETS / shell
        folder.mkdir(parents=True, exist_ok=True)
        glb = folder / f"{shell}.glb"
        rec = model(SHELLS / f"{entry['program']}.kiln.js", entry.get("params", {}), glb)
        d = definition(shell, entry, rec)
        d["stamp"] = stamp(entry)
        d["triangles"] = rec["tris"]
        (folder / f"{shell}.station.json").write_text(json.dumps(d, indent=1) + "\n")
        print(f"{shell}: {d['kind']} {d['size_cells']} cells, {len(d['sockets'])} sockets, {rec['tris']} triangles")
    for f in ASSETS.glob("*/*.station.json"):
        if f.parent.name not in shells:
            print(f"note: {f.parent.name} is not in shells.yaml; delete its folder to drop it")
    if a.no_godot:
        return 0
    structure.run(["godot", "--headless", "--path", str(REPO), "--import"])
    print(structure.run(["godot", "--headless", "--path", str(REPO), "--script", "tools/station_shells.gd"]).strip()[-2000:])
    done = subprocess.run(["godot", "--headless", "--path", str(REPO), "--script", "tools/station_fit.gd", "--", "--write"],
                          capture_output=True, text=True)
    print("\n".join(l for l in done.stdout.splitlines() if not l.startswith("Godot")))
    return done.returncode


def cmd_check(a) -> int:
    bad = 0
    shells = manifest().get("shells", {})
    for shell, entry in shells.items():
        f = ASSETS / shell / f"{shell}.station.json"
        found = []
        if not f.exists() or not (ASSETS / shell / f"{shell}.glb").exists():
            found.append("not built (run shells.py build)")
        elif json.loads(f.read_text()).get("stamp") != stamp(entry):
            found.append("program, kit or params changed since the build (run shells.py build)")
        print(f"{'FAIL' if found else 'ok  '}  {shell}" + "".join(f"\n      {p}" for p in found))
        bad += bool(found)
    for f in ASSETS.glob("*/*.station.json"):
        if f.parent.name not in shells:
            print(f"FAIL  {f.parent.name}\n      built but not in shells.yaml")
            bad += 1
    return 1 if bad else 0


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("sweep")
    s.add_argument("kinds", nargs="*")
    s.set_defaults(fn=cmd_sweep)
    s = sub.add_parser("build")
    s.add_argument("shells", nargs="*")
    s.add_argument("--no-godot", action="store_true", help="write the models and definitions only")
    s.set_defaults(fn=cmd_build)
    s = sub.add_parser("check")
    s.set_defaults(fn=cmd_check)
    a = p.parse_args()
    try:
        return a.fn(a)
    except structure.Fail as e:
        print(f"error: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
