# Scout shape fit (exploratory)

Experimental, inline work: fit a parametric scout shell to the cinematic concept art
(`assets/media/render_style/style_4_cinematic.png`) by matching the projected outline. Not a cadkit scene and not
part of the build. The numbers here are candidates for the scout's `program.yaml`, nothing reads them yet.

| File | What it does |
| --- | --- |
| `scout_program_6m.yaml` | Scratch program at 6 m tall, traced from the side profile (`trace.py`, `make_program.py`) |
| `shape.py` | The shell as plain numpy: stations, rolled collar, visor opening, glass, duct, deck; the pinhole camera |
| `art_trace.py` | The art's outline, ignore areas and landmarks, traced by eye (pixels) |
| `fit.py` | Varies camera and shape numbers to match the outline and landmarks (scipy Powell) |
| `scout_blender_fit.py` | Renders a fit in Blender with the fitted camera (`scout_blender.py` holds helpers and the first hand fit) |
| `overlay_hd.py` | Lays a render over the art |
| `scout_shell_6m.py`, `render_views.py` | The earlier build123d loft of the side-profile trace, and its orthographic views |
| `thruster.py`, `fit_thruster.py` | The side thruster pod on its own: key dimensions, fit to its outline (camera from the hull fit) |
| `mount.py`, `fit_mount.py` | The thruster's mount: round bay draped on the flank (trim ring, recess) and the yoke frame, fitted to landmarks |
| `dump_parts.py`, `scout_blender_parts.py` | Write any of hull, thruster, mount to one JSON and render it in Blender with the fitted camera |
| `results/` | The fitted numbers and overlays |

Run from this folder (outputs go to the git-ignored `out/`):

```bash
uv run --project ../cadkit python fit.py scout_program_6m.yaml out 10
```

```bash
blender -b -P scout_blender_fit.py -- scout_program_6m.yaml out/fit.json "$PWD/out/blender_fit.png"
```

Assembly (hull + starboard and port thruster and mount), after the three fits:

```bash
uv run --project ../cadkit python dump_parts.py out/parts_all.json hull thruster mount mirror
```

```bash
blender -b -P scout_blender_parts.py -- out/parts_all.json "$PWD/out/blender_assembly.png"
```

The pod is held in the yoke: `fit_thruster.py ... results/mount_fit.json` puts its centre on the yoke's centre line
and lets it slide along it. `results/thruster_fit_free.json` is the earlier fit with the pod placed freely.

Known limits: the hull's width (4.4 m) and the lens (50 mm) are not determined by this one view.
