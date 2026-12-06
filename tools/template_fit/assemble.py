# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "trimesh", "networkx"]
# ///
"""Put the tuned scripted parts together into one model (#2262).

    uv run assemble.py <scripted_dir>

Reads every <part>.json and <part>.glb that fit_part.py wrote, mirrors the parts marked for it, and writes model.glb
(one node per solid), model_tinted.glb (one colour per part) and parts.md (a table of each part's scores).
"""
import json
import sys
from pathlib import Path

import trimesh

PALETTE = [(150, 155, 162), (230, 159, 0), (86, 180, 233), (0, 158, 115), (240, 228, 66), (0, 114, 178), (213, 94, 0),
           (204, 121, 167), (148, 103, 189), (140, 86, 75), (127, 201, 127), (255, 127, 80), (64, 224, 208)]


def main() -> None:
    folder = Path(sys.argv[1])
    reports = sorted((json.loads(p.read_text()) for p in folder.glob("*.json")), key=lambda r: -r["lump_m3"])
    model, tinted, rows, total = trimesh.Scene(), trimesh.Scene(), [], 0
    for i, r in enumerate(reports):
        tris = 0
        for name, mesh in trimesh.load(folder / f"{r['part']}.glb", force="scene").geometry.items():
            copies = [(name, mesh)]
            if r["mirror"]:
                twin = mesh.copy(); twin.vertices[:, 0] *= -1; twin.invert(); copies.append((name + "_port", twin))
            for n, m in copies:
                model.add_geometry(m, node_name=n, geom_name=n)
                c = m.copy(); c.visual = trimesh.visual.ColorVisuals(c, face_colors=[*PALETTE[i % len(PALETTE)], 255])
                tinted.add_geometry(c, node_name=n, geom_name=n); tris += len(m.faces)
        total += tris
        f, s = r["fitter"], r["snapped"]
        rows.append(f"| {r['part']} | {len(r['snapped']['params'])} | {f['score']:.2f} | {r['first_guess']['score']:.2f} | {r['tuned']['score']:.2f} | "
                    f"{s['score']:.2f} | {f['triangles'] * (2 if r['mirror'] else 1)} | {tris} | {'yes' if r['mirror'] else ''} |")
    model.export(folder / "model.glb"); tinted.export(folder / "model_tinted.glb")
    head = "| Part | Numbers | Fitter | First guess | Tuned | Snapped | Fitter triangles | Script triangles | Mirrored |\n| --- | --- | --- | --- | --- | --- | --- | --- | --- |\n"
    (folder / "parts.md").write_text(head + "\n".join(rows) + f"\n\nTotal triangles: {total}\n")
    print(head + "\n".join(rows)); print("total triangles", total)


if __name__ == "__main__":
    main()
