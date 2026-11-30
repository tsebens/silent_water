"""service_hatch: a framed steel service hatch, about 1.0 m wide and 0.8 m tall. A facility part (docs/asset_process.md, 10.1).

Frame: floor at Y=0, centred on X, outer face plane at Z=0 facing +Z, the frame's depth behind it (Z < 0). A steel frame
with a recessed door leaf, a handle, corner and side bolts, and a label plate (no legible text). The amber lamp bar is
static geometry in its own GLB (`LampBar`), separate only so the amber lamps can be judged in the look review; it is not a
behaviour hook and nothing lights it. The `Centre` anchor is the hatch centre, (0, 0.4, 0): place the hatch by
subtracting 0.4 m from a service point's y. No script. Parameters in millimetres.
"""
import json

from cadkit.solids import Solid, at, bbox_mm, box, expect, export_solids_glb, prism
from cadkit.library import note, out_dir, res, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "service_hatch", "facility_parts"
USES: list[str] = []
W, H, DEPTH = 1000.0, 800.0, 100.0        # frame outer size and depth behind the outer face
BORDER = 80.0                              # frame rail width
RECESS = 40.0                              # depth of the door recess
LEAF_GAP = 10.0                            # leaf set in from the recess walls
BUDGET = 2000
LAMP_W, LAMP_H, LAMP_D = 420.0, 28.0, 6.0


def hatch_solids() -> list[Solid]:
    frame = at(box(W, H, DEPTH, chamfer_mm=6.0), 0, H / 2, -DEPTH)
    frame = frame - at(box(W - 2 * BORDER, H - 2 * BORDER, RECESS), 0, H / 2, -RECESS)
    iw, ih = W - 2 * BORDER - 2 * LEAF_GAP, H - 2 * BORDER - 2 * LEAF_GAP
    leaf = at(box(iw, ih, RECESS - 14.0), 0, H / 2, -RECESS)
    handle = at(box(180.0, 24.0, 22.0, chamfer_mm=4.0), 0.25 * iw, H / 2, -RECESS + 12.0 - 8.0)
    body = [Solid(frame, "infra_metal"), Solid(leaf, "infra_metal_light"), Solid(handle, "trim_black")]
    bolts = [(sx * (W / 2 - BORDER / 2), y) for sx in (-1, 1) for y in (BORDER / 2, H / 2, H - BORDER / 2)]
    bolts += [(sx * 250.0, BORDER / 2) for sx in (-1, 1)]
    bolt_shapes = [at(prism(6, 14.0, 8.0), x, y, -8.0) for x, y in bolts]
    body.append(Solid(bolt_shapes[0].fuse(*bolt_shapes[1:]) if len(bolt_shapes) > 1 else bolt_shapes[0], "trim_black"))
    body.append(Solid(at(box(160.0, 44.0, 3.0), 0, BORDER / 2, -3.0), "label_plate"))
    return body


def lamp_solids() -> list[Solid]:
    return [Solid(at(box(LAMP_W, LAMP_H, LAMP_D, chamfer_mm=1.5), 0, H - BORDER / 2, -LAMP_D), "infra_lamp_amber")]


def checks(body: list[Solid], lamp: list[Solid]) -> None:
    allp = body + lamp
    lo = [min(bbox_mm(s.shape)[0][i] for s in allp) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in allp) for i in range(3)]
    expect(abs(hi[2]) < 0.01, f"outer face is at Z=0 facing +Z; the highest point is Z={hi[2]:.2f} mm")
    expect(abs(lo[2] + DEPTH) < 0.01, f"frame depth {-lo[2]:.1f} mm behind the outer face; expected {DEPTH:g}")
    expect(abs(lo[1]) < 0.01, f"grounded at Y=0; the lowest point is Y={lo[1]:.2f} mm")
    expect(abs((hi[0] - lo[0]) - W) < 0.01 and abs(hi[0] + lo[0]) < 0.01, f"centred on X, {W:g} mm wide; got {lo[0]:.1f}..{hi[0]:.1f}")
    expect(abs((hi[1] - lo[1]) - H) < 0.01, f"{H:g} mm tall; got {hi[1] - lo[1]:.1f}")
    expect(lo[0] >= -W / 2 - 0.01 and hi[0] <= W / 2 + 0.01, "nothing outside the frame width")
    expect(len(body[0].shape.solids()) == 1, "frame is one solid")
    ly = bbox_mm(lamp[0].shape)
    expect(ly[0][1] >= H - BORDER - 0.01 and ly[1][1] <= H + 0.01, "lamp bar sits in the top rail")


def _review(d) -> None:
    c = [0.0, 0.4, 0.0]
    cams = [
        {"name": "front", "pos": [0.0, 0.4, 2.6], "look_at": c, "fov": 40.0},
        {"name": "three_quarter", "pos": [1.5, 1.0, 2.0], "look_at": c, "fov": 40.0},
        {"name": "lamp_close", "pos": [0.4, 0.95, 0.9], "look_at": [0.0, 0.76, 0.0], "fov": 35.0},
        {"name": "side", "pos": [2.6, 0.4, -0.05], "look_at": [0.0, 0.4, -0.05], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    for n in (".gdignore", "cameras.json"):
        note(review / n)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    body, lamp = hatch_solids(), lamp_solids()
    checks(body, lamp)
    rb = export_solids_glb(body, d / f"{SLUG}_body.glb", "ServiceHatchBody")
    rl = export_solids_glb(lamp, d / f"{SLUG}_lamp.glb", "ServiceHatchLamp")
    tris = rb["triangles"] + rl["triangles"]
    expect(tris <= BUDGET, f"{tris} triangles; facility_parts budget {BUDGET}")
    s = Scene("ServiceHatch", script=None)
    s.node("Body", instance=rb["glb"])
    s.node("LampBar", instance=rl["glb"])
    s.node("Centre", type_="Marker3D", props={"transform": Xform(origin=(0.0, H / 2000, 0.0))})
    s.write(d / f"{SLUG}.tscn")
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "Framed steel service hatch, 1.0 m wide by 0.8 m tall, recessed door leaf with handle, bolts and a label "
                   "plate (no text). The amber lamp bar is static geometry in its own node (LampBar), not a behaviour hook. "
                   "Static; no script. The Centre Marker3D is the hatch centre, (0, 0.4, 0): place it by subtracting 0.4 m "
                   "from a service point's y.",
        "tags": ["hatch", "service", "facility", "door", "frame", "lamp", "amber", "static"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [W, H],
        "stand_out_mm": 0.0,
        "mount": "floor at Y=0, centred on X, outer face plane at Z=0 facing +Z, frame depth behind it (to Z=-0.1 m)",
        "anchor": "Centre (Marker3D) at the hatch centre, (0, 0.4, 0)",
        "uses": [],
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
