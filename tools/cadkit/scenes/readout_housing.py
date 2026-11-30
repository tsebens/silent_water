"""readout_housing: the housing for a junction readout: a recessed dark display plate in a heavy bezel. A facility part (docs/asset_process.md, 10.1).

Frame: the face centre at the origin, the bezel's outer plane at Z=0 facing +Z, the housing behind it (Z < 0). Two
named sizes, each its own scene: `readout_housing_field` (face 0.45 x 0.3 m) and `readout_housing_standard` (face
0.5 x 0.35 m). A `readout` Marker3D sits on the face centre, 2 mm proud of the face, where the readout's Label3D goes.
The face is a separate dark plate inside a pocket in the bezel, so nothing is coplanar behind the anchor. Static; no
script; site arcs instance the matching size unscaled. Parameters in millimetres.
"""
import json

from cadkit.solids import Solid, at, bbox_mm, box, expect, export_solids_glb, prism
from cadkit.library import note, out_dir, res, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "readout_housing", "facility_parts"
USES: list[str] = []
SIZES = {"field": (450.0, 300.0), "standard": (500.0, 350.0)}   # face width, height
LIP = 8.0            # bezel lip over the pocket wall, all round
BORDER = 55.0        # bezel width beyond the pocket
DEPTH = 70.0         # bezel depth behind its outer plane
POCKET = 30.0        # pocket depth from the outer plane
PLATE_T = 6.0        # display plate thickness
PROUD = 2.0          # the anchor stands this far out of the face
BUDGET = 1000


def bezel_solid(fw: float, fh: float) -> Solid:
    pw, ph = fw + 2 * LIP, fh + 2 * LIP
    w, h = pw + 2 * BORDER, ph + 2 * BORDER
    frame = at(box(w, h, DEPTH, chamfer_mm=8.0), 0, 0, -DEPTH)
    frame = frame - at(box(pw, ph, POCKET), 0, 0, -POCKET)
    bolts = [at(prism(6, 10.0, 6.0), sx * (w / 2 - BORDER / 2), sy * (h / 2 - BORDER / 2), -6.0)
             for sx in (-1, 1) for sy in (-1, 1)]
    return Solid(frame.fuse(*bolts), "trim_black")


def plate_solid(fw: float, fh: float) -> Solid:
    """The display plate: its back is on the pocket floor (overlapping by 0 is avoided: it sits in the pocket)."""
    return Solid(at(box(fw, fh, PLATE_T), 0, 0, -POCKET), "readout_face")


def face_z() -> float:
    return -POCKET + PLATE_T


def checks(name: str, fw: float, fh: float, bezel: Solid, plate: Solid) -> None:
    plo, phi = bbox_mm(plate.shape)
    blo, bhi = bbox_mm(bezel.shape)
    expect(abs((phi[0] - plo[0]) - fw) < 0.02 * 1000 and abs((phi[1] - plo[1]) - fh) < 0.02 * 1000,
           f"{name}: face {fw:g} x {fh:g} mm within 20; got {phi[0] - plo[0]:.1f} x {phi[1] - plo[1]:.1f}")
    expect(abs(plo[0] + phi[0]) < 0.01 and abs(plo[1] + phi[1]) < 0.01, f"{name}: face centred on the origin")
    expect(abs(phi[2] - face_z()) < 0.01, f"{name}: face plane at Z={face_z():g}; got {phi[2]:.2f}")
    expect(abs(bhi[2]) < 0.01, f"{name}: bezel outer plane at Z=0; got {bhi[2]:.2f}")
    expect(phi[2] < bhi[2] - PROUD, f"{name}: the face is recessed behind the bezel's outer plane")
    expect(plo[0] > blo[0] + BORDER and phi[0] < bhi[0] - BORDER, f"{name}: the plate sits inside the bezel")
    expect(len(bezel.shape.solids()) == 1, f"{name}: bezel is one solid")
    # Nothing but the anchor stands in front of the face: the bezel and the plate are the only solids, and the plate's
    # front is the highest thing inside the pocket. The anchor plane must not match any face plane.
    anchor = face_z() + PROUD
    expect(abs(anchor - phi[2] - PROUD) < 1e-6 and anchor < bhi[2], f"{name}: anchor 2 mm proud of the face, inside the pocket")
    expect(abs(anchor - bhi[2]) > 1.0 and abs(anchor + POCKET) > 1.0, f"{name}: no face coplanar with the anchor plane")


def _review(d) -> None:
    cams = [
        {"name": "front", "pos": [0.0, 0.0, 1.6], "look_at": [0.0, 0.0, 0.0], "fov": 40.0},
        {"name": "three_quarter", "pos": [0.8, 0.5, 1.1], "look_at": [0.0, 0.0, -0.03], "fov": 40.0},
        {"name": "side", "pos": [1.4, 0.0, -0.03], "look_at": [0.0, 0.0, -0.03], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    for n in (".gdignore", "cameras.json"):
        note(review / n)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    tris = 0
    for name, (fw, fh) in SIZES.items():
        bezel, plate = bezel_solid(fw, fh), plate_solid(fw, fh)
        checks(name, fw, fh, bezel, plate)
        rb = export_solids_glb([bezel], d / f"{SLUG}_{name}_bezel.glb", f"ReadoutHousing{name.title()}Bezel")
        rp = export_solids_glb([plate], d / f"{SLUG}_{name}_face.glb", f"ReadoutHousing{name.title()}Face")
        t = rb["triangles"] + rp["triangles"]
        expect(t <= BUDGET, f"{name}: {t} triangles; facility_parts budget {BUDGET}")
        tris = max(tris, t)
        s = Scene("ReadoutHousing" + name.title(), script=None)
        s.node("Bezel", instance=rb["glb"])
        s.node("Face", instance=rp["glb"])
        s.node("readout", type_="Marker3D", props={"transform": Xform(origin=(0.0, 0.0, (face_z() + PROUD) / 1000))})
        s.write(d / f"{SLUG}_{name}.tscn")
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "Readout housing: a recessed dark display plate in a heavy bezel, for the junction readout beside the "
                   "breaker hatch. Two named sizes, one scene each: readout_housing_field (face 0.45 x 0.3 m) and "
                   "readout_housing_standard (face 0.5 x 0.35 m). The `readout` Marker3D is the face centre, 2 mm proud "
                   "of the face, where JunctionReadout's Label3D sits. Static; no script; instance the matching size unscaled.",
        "tags": ["readout", "display", "bezel", "junction", "facility", "static", "field", "standard"],
        "scene": res(d / f"{SLUG}_standard.tscn"),
        "variants": {n: res(d / f"{SLUG}_{n}.tscn") for n in SIZES},
        "footprint_mm": [SIZES["standard"][0] + 2 * (LIP + BORDER), SIZES["standard"][1] + 2 * (LIP + BORDER)],
        "stand_out_mm": 0.0,
        "mount": "face centre at the origin, bezel outer plane at Z=0 facing +Z, housing behind it (to Z=-0.07 m)",
        "anchor": "readout (Marker3D) on the face centre, 2 mm proud of the face (Z=-0.022 m)",
        "uses": USES,
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
