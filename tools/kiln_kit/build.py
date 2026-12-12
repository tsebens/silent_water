"""Build a structure's kiln model with the structure kit (#2377).

    python3 tools/kiln_kit/build.py <structure> <out_dir> [--views]

Puts `kit.js` in front of `structures/<structure>.kiln.js`, runs kiln on the result and writes, in <out_dir>:
`<structure>.glb`, `<structure>.sockets.json` (where the game places parts) and `<structure>.report.json` (bounds and
triangles, in all and by palette role). `--views` also writes kiln's contact sheet, `<structure>.views.png`.

Kiln is not committed. Install it once (`npm install --prefix <dir> @instruktlabs/kiln`) and name that folder in
KILN_DIR (default /tmp/kiln).
"""
import json
import os
import struct
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent


def read_glb(path: Path) -> dict:
    data = path.read_bytes()
    n = struct.unpack_from("<I", data, 12)[0]
    return json.loads(data[20:20 + n])


def triangles_by_role(js: dict) -> dict[str, int]:
    out: dict[str, int] = {}
    for mesh in js.get("meshes", []):
        for prim in mesh["primitives"]:
            acc = js["accessors"][prim["indices"] if "indices" in prim else prim["attributes"]["POSITION"]]
            role = js["materials"][prim["material"]].get("name", "?") if "material" in prim else "?"
            out[role] = out.get(role, 0) + acc["count"] // 3
    return dict(sorted(out.items()))


def sockets(js: dict) -> list[dict]:
    out = []
    for node in js["nodes"]:
        s = node.get("extras", {}).get("kit_socket")
        if s:
            out.append({"name": s["name"], "kind": s["kind"], "at": [round(v, 4) for v in node.get("translation", [0, 0, 0])],
                        "normal": s["normal"], "size": s["size"]})
    return out


def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 2:
        print(__doc__)
        return 2
    name, out = args[0], Path(args[1]).resolve()
    out.mkdir(parents=True, exist_ok=True)
    kiln = Path(os.environ.get("KILN_DIR", "/tmp/kiln")) / "node_modules" / ".bin" / "kiln"
    if not kiln.exists():
        print(f"kiln is not installed at {kiln}: npm install --prefix <dir> @instruktlabs/kiln, then set KILN_DIR")
        return 2
    source = out / f"{name}.full.kiln.js"
    source.write_text((HERE / "kit.js").read_text() + "\n" + (HERE / "structures" / f"{name}.kiln.js").read_text())
    glb = out / f"{name}.glb"
    cmd = [str(kiln), "render", str(source), "--out", str(glb), "--json", "--detail", "lean"]
    if "--views" in sys.argv:
        cmd += ["--views", str(out / f"{name}.views.png")]
    run = subprocess.run(cmd, capture_output=True, text=True, cwd=out)
    try:
        receipt = json.loads(run.stdout)
    except json.JSONDecodeError:
        print(run.stdout[-2000:], run.stderr[-2000:])
        return 1
    if not receipt.get("ok", True) or not glb.exists():
        print(json.dumps(receipt, indent=1)[:4000])
        return 1
    js = read_glb(glb)
    socks = sockets(js)
    (out / f"{name}.sockets.json").write_text(json.dumps(socks, indent=1) + "\n")
    report = {"structure": name, "triangles": receipt["tris"], "triangles_by_role": triangles_by_role(js),
              "bounds_m": {"min": [round(v, 4) for v in receipt["bounds"]["min"]], "max": [round(v, 4) for v in receipt["bounds"]["max"]]},
              "sockets": [s["name"] for s in socks], "warnings": receipt.get("warnings", [])}
    (out / f"{name}.report.json").write_text(json.dumps(report, indent=1) + "\n")
    print(json.dumps(report, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
