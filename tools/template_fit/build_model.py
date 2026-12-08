# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "scikit-image", "trimesh", "pillow", "networkx", "manifold3d", "build123d==0.13.0"]
# ///
"""Build the whole scripted model from the part scripts and their tuned numbers (#2262).

    uv run build_model.py <work_dir> <out_dir> [--no-render]

<work_dir> holds what the fitting steps wrote: scripted_all/<part>.json (fit_part.py), regions/<part>.json
(region_part.py; such a part is built at its script's numbers) and features/<part>.json (fit_feature.py). Unlike
assemble.py, which stitches the GLBs the fitters left, this builds every part afresh:

- each CAD solid is tessellated only as finely as its triangle budget allows (BUDGET, or the script's TRIANGLES): the
  fitters tessellate at 4 mm for scoring, which costs a sphere thousands of triangles;
- a part with `CUTS` and `cutter` has its hole taken out of the host solid (the dome's window out of the hull);
- surface features are built on their host as it now is.

Writes parts/<part>.glb (one object per solid, starboard or centre only), model.glb (port copies included, one colour
per part), model.json (per part: solids, triangles, mirror, materials) and a sheet.
"""
import argparse
import json
import sys
from pathlib import Path

import numpy as np
import trimesh

from fit_part import load_part
from relief import Model
from template_fit import render_sheet

BUDGET = 400                        # triangles per CAD solid unless the script says otherwise
STEPS = [(0.004, 0.35), (0.008, 0.5), (0.015, 0.65), (0.03, 0.8), (0.05, 1.0), (0.08, 1.2)]
PALETTE = [(165, 168, 172), (230, 159, 0), (86, 180, 233), (0, 158, 115), (240, 228, 66), (0, 114, 178), (213, 94, 0), (204, 121, 167),
           (148, 103, 189), (140, 86, 75), (127, 201, 127), (255, 127, 80), (64, 224, 208), (220, 50, 80), (120, 200, 255)]


def tessellate(shape, budget: int) -> tuple[trimesh.Trimesh, float]:
    """The finest tessellation of a CAD shape within the budget (a mesh is passed through), and its tolerance."""
    if isinstance(shape, trimesh.Trimesh):
        return shape, 0.0
    best = None
    for tol, ang in reversed(STEPS):                              # coarse to fine: OCCT keeps the finest mesh it has made of a shape
        verts, tris = shape.tessellate(tol, ang)
        if best is not None and len(tris) > budget:
            break
        best = (verts, tris, tol)
    verts, tris, tol = best
    return trimesh.Trimesh(np.array([[v.X, v.Y, v.Z] for v in verts]), np.array(tris), process=True), tol


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("work"); ap.add_argument("out"); ap.add_argument("--no-render", action="store_true")
    args = ap.parse_args()
    work, out = Path(args.work), Path(args.out); (out / "parts").mkdir(parents=True, exist_ok=True)
    here = Path(__file__).parent / "parts"
    sys.path.insert(0, str(here))
    volume = sorted((json.loads(p.read_text()) for p in (work / "scripted_all").glob("*.json")), key=lambda r: -r["lump_m3"])
    built: dict[str, dict] = {}                                   # part -> {solids: {name: mesh}, mirror, materials, tolerance}
    for r in volume:
        part = load_part(here / f"{r['part']}.py")
        solids, tols = {}, {}
        for name, shape in part.build(r["snapped"]["params"]).items():
            solids[name], tols[name] = tessellate(shape, getattr(part, "TRIANGLES", {}).get(name, BUDGET))
        built[part.NAME] = {"solids": solids, "mirror": bool(getattr(part, "MIRROR", False)), "materials": getattr(part, "MATERIALS", {}), "tolerance_m": tols}
    # Parts fitted to a colour region: built at their script's numbers, and their hole cut from the host.
    for r in sorted((work / "regions").glob("*.json")):
        r = json.loads(r.read_text())
        if "part" not in r:
            continue
        part = load_part(here / f"{r['part']}.py")
        p = {k: v[0] for k, v in part.PARAMS.items()}
        assert not hasattr(part, "check") or part.check(p), f"{part.NAME}: numbers break its own check"
        solids, tols = {}, {}
        for name, shape in part.build(p).items():
            solids[name], tols[name] = tessellate(shape, getattr(part, "TRIANGLES", {}).get(name, BUDGET))
        built[part.NAME] = {"solids": solids, "mirror": bool(getattr(part, "MIRROR", False)), "materials": getattr(part, "MATERIALS", {}), "tolerance_m": tols}
        if hasattr(part, "CUTS"):
            host_part, host_solid = part.CUTS.split("/")
            hole, _ = tessellate(part.cutter(p), 4000)
            host = built[host_part]["solids"][host_solid]
            cut = trimesh.boolean.difference([host, hole], engine="manifold")
            assert cut.is_watertight and len(cut.faces) > 0, f"{part.NAME}: the cut left {part.CUTS} open"
            built[host_part]["solids"][host_solid] = cut
            built[host_part].setdefault("cut_by", []).append(part.NAME)
    # Surface features: built on their host as it stands now.
    for r in sorted((work / "features").glob("*.json")):
        r = json.loads(r.read_text())
        part = load_part(here / f"{r['part']}.py")
        host_part, host_solid = part.HOST.split("/")
        host = Model([(part.HOST, built[host_part]["solids"][host_solid])])
        built[part.NAME] = {"solids": part.build(r["snapped"]["params"], host.pts, host.nrm), "mirror": bool(getattr(part, "MIRROR", False)),
                            "materials": getattr(part, "MATERIALS", {}), "tolerance_m": {}, "host": part.HOST}

    model, manifest = trimesh.Scene(), []
    for i, (name, b) in enumerate(built.items()):
        scene, tris = trimesh.Scene(), 0
        tint = [int(255 * (v / 255) ** 2.2) for v in PALETTE[i % len(PALETTE)]] + [255]      # the viewer reads vertex colours as linear
        for solid, mesh in b["solids"].items():
            scene.add_geometry(mesh, node_name=solid, geom_name=solid)
            copies = [(f"{name}/{solid}", mesh)]
            if b["mirror"]:
                twin = mesh.copy(); twin.vertices[:, 0] *= -1; twin.invert(); copies.append((f"{name}/{solid}_port", twin))
            for n, m in copies:
                c = m.copy(); c.visual = trimesh.visual.ColorVisuals(c, face_colors=tint); model.add_geometry(c, node_name=n, geom_name=n); tris += len(m.faces)
        scene.export(out / "parts" / f"{name}.glb")
        manifest.append({"part": name, "mirror": b["mirror"], "triangles": tris, "solids": {s: int(len(m.faces)) for s, m in b["solids"].items()},
                         "materials": b["materials"], "tolerance_m": b["tolerance_m"], **{k: b[k] for k in ("host", "cut_by") if k in b}})
    model.export(out / "model.glb")
    total = sum(m["triangles"] for m in manifest)
    (out / "model.json").write_text(json.dumps({"triangles": total, "parts": manifest}, indent=1) + "\n")
    for m in manifest:
        print(f"{m['part']:14s} {m['triangles']:6d}  {m['solids']}")
    print("total", total)
    if not args.no_render:
        render_sheet(out / "model.glb", out / "sheet_model.png", f"Scripted scout: {len(manifest)} parts, {total:,} triangles (one colour per part)", None)


if __name__ == "__main__":
    main()
