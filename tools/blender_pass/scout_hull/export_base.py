"""cadkit side of the inline Blender pass (#2260): the scout shell's smooth body with its seats cut, the bands, the belly
hatch seam ring, each named seam cutter and every fastener well point, written for Blender. Not a cadkit scene: it writes nothing under assets/.

Run from the repository root:  uv run --project tools/cadkit python tools/blender_pass/scout_hull/export_base.py <base_dir>"""
import json, sys
from pathlib import Path
sys.path.insert(0, "tools/cadkit/scenes")
import build123d as bd
import scout_hull_shell as h

out = Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
p = h.load()
body, bands, seam, ss, layout = None, None, None, None, None
body = h.hull(p)
for k, s in h.seats(p).items():
    body = body - h.frame_solid(s["cutter"], s["pos"], s["axis"])
grown = h.hull(p, h.BAND_T)
bands = None
for z0, z1 in p["plates"]["band_z"]:
    slab = h.at(bd.Box(6000, 6000, 1000 * (z1 - z0), align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)), 0, 0, 1000 * z0, rx=0.1)
    b = (grown & slab) - h.hull(p)
    bands = b if bands is None else bands + b
bd.export_stl(body, str(out / "body.stl"), tolerance=0.3, angular_tolerance=0.08)
bd.export_stl(bands, str(out / "bands.stl"), tolerance=0.3, angular_tolerance=0.08)
cut = out / "cutters"; cut.mkdir(exist_ok=True)
for name, c in h.seam_cutters(p).items():
    bd.export_stl(c, str(cut / f"{name}.stl"), tolerance=0.3, angular_tolerance=0.1)
runs = h.well_points(p)
json.dump({"runs": {k: [{"p": list(pt), "n": list(n)} for pt, n in v] for k, v in runs.items()},
           "plates": p["plates"], "hatches": p["hatches"], "dome": p["dome"]}, open(out / "layout.json", "w"), indent=1)
print("ok", {k: round(v, 1) for k, v in {"body_m3": body.volume / 1e9, "bands_m3": bands.volume / 1e9}.items()})
