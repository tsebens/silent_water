"""jump_seat: a fold-down jump seat drawn deployed (furniture, no behaviour of its own).

Brief (#1825, survivors): a small seat pad, a back pad, a hinge pivot and a mount plate that sits flat on the
bulkhead face. The bulkhead face is the plane Z=0; the seat stands out toward -Z and the occupant faces -Z.
The parent binds the seating script on a node above this scene and points `sit_point` at SitPoint; the folding
motion belongs to that script, which turns SeatHinge about X.
"""
import build123d as bd

from cadkit.solids import Solid, at, box, expect, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "jump_seat", "furniture"
USES: list[str] = []
SEAT_Y, PAD_T, PAD_W, PAD_D = 450.0, 60.0, 360.0, 340.0     # seat top height, pad thickness, width, depth (seated adult)
PLATE_W, PLATE_H, PLATE_T, PLATE_Y = 420.0, 800.0, 20.0, 520.0
BACK_W, BACK_H, BACK_T, BACK_Y = 340.0, 380.0, 50.0, 500.0   # back pad bottom edge height
HINGE_Y, HINGE_Z = SEAT_Y - PAD_T / 2, -PLATE_T - 15.0
FOLDED_D_MM = PLATE_T + PAD_T + BACK_T                       # depth when folded up against the plate


def solids() -> tuple[list[Solid], list[Solid]]:
    """The fixed part (plate, hinge bar, brackets) and the folding part (seat pad, back pad), both in seat coordinates."""
    plate = at(box(PLATE_W, PLATE_H, PLATE_T, chamfer_mm=6), y=PLATE_Y, z=-PLATE_T)    # Z -20..0, flat on the bulkhead
    pad = at(box(PAD_W, PAD_T, PAD_D, chamfer_mm=12), y=SEAT_Y - PAD_T / 2, z=-PLATE_T - PAD_D)
    back = at(box(BACK_W, BACK_H, BACK_T, chamfer_mm=12), y=BACK_Y + BACK_H / 2, z=-PLATE_T - BACK_T)
    hinge = at(box(PAD_W + 40, 30, 30, chamfer_mm=5, base_z=False), y=HINGE_Y, z=HINGE_Z)
    brackets = [at(box(24, 70, 50, chamfer_mm=4), sx * (PAD_W / 2 + 20), HINGE_Y, -PLATE_T - 50) for sx in (-1, 1)]

    plo, phi = bbox_mm(pad)
    expect(abs(phi[1] - SEAT_Y) < 1, f"seat top at {SEAT_Y:.0f} mm: {phi[1]:.0f}")
    expect(400 <= phi[1] <= 480, f"seat height {phi[1]:.0f} mm suits a seated adult")
    expect(300 <= phi[2] - plo[2] <= 420, f"seat depth {phi[2] - plo[2]:.0f} mm suits a seated adult")
    mlo, mhi = bbox_mm(plate)
    expect(abs(mhi[2]) < 0.5, f"mount plate back face flat on the bulkhead at Z=0: {mhi[2]:.2f}")
    expect(abs(mhi[2] - mlo[2] - PLATE_T) < 0.5, "mount plate is a flat slab of its thickness")
    blo, bhi = bbox_mm(back)
    expect(abs(bhi[2] - mlo[2]) < 0.5, "back pad sits on the plate's outer face")
    expect(bhi[1] > phi[1] + 300, f"back pad top {bhi[1]:.0f} mm reaches the sitter's back")
    expect(plo[2] < mlo[2], "seat pad stands out from the plate")
    expect(FOLDED_D_MM < 150, f"folded depth {FOLDED_D_MM:.0f} mm fits beside the hatch and the suit lockers")
    fixed = [Solid(plate, "trim_black"), Solid(hinge, "trim_black")] + [Solid(b, "trim_black") for b in brackets]
    return fixed, [Solid(pad, "upholstery", wear_source=True), Solid(back, "upholstery")]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    fixed, folding = solids()
    rep = export_solids_glb(fixed, d / f"{SLUG}.glb", "JumpSeat")
    rpad = export_solids_glb(folding, d / f"{SLUG}_pad.glb", "JumpSeatPad")
    s = Scene("JumpSeat")
    s.node("Model", instance=rep["glb"])
    s.node("SeatHinge", props={"transform": Xform(origin=(0, HINGE_Y / 1000, HINGE_Z / 1000))})
    # The pad geometry is in seat coordinates, so the instance is offset back by the hinge origin.
    s.node("Pad", parent="SeatHinge", instance=rpad["glb"],
           props={"transform": Xform(origin=(0, -HINGE_Y / 1000, -HINGE_Z / 1000))})
    s.node("SitPoint", props={"transform": Xform(origin=(0, SEAT_Y / 1000, -(PLATE_T + PAD_D / 2) / 1000))})
    grab_shape = s.sub("BoxShape3D", "grab", {"size": (0.42, 0.8, 0.42)})
    s.node("Grab", type_="StaticBody3D", props={"collision_layer": 2, "collision_mask": 0})
    s.node("Shape", parent="Grab", type_="CollisionShape3D",
           props={"transform": Xform(origin=(0, 0.52, -0.21)), "shape": grab_shape})
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "furniture",
        "summary": "Fold-down jump seat drawn deployed: seat pad, back pad, hinge and a mount plate flat on the bulkhead. Faces -Z.",
        "tags": ["seat", "jump seat", "fold-down", "bulkhead", "survivor"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": None, "bind_on_parent": "a seating script; sit_point = <instance>/SitPoint, folds about <instance>/SeatHinge (X); the seat and back pads are children of SeatHinge"},
        "footprint_mm": [PLATE_W, PLATE_T + PAD_D],
        "mount": "plate back face flat on a bulkhead (the Z=0 plane), seat standing out toward -Z; occupant faces -Z",
        "seated_eye_height_m": 1.2,
        "folded_depth_mm": FOLDED_D_MM,
        "triangles": rep["triangles"] + rpad["triangles"],
    })
    return {"slug": SLUG, "triangles": rep["triangles"] + rpad["triangles"]}
