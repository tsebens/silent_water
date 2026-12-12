"""docking_collar: the mating ring of a closed dock (#842), where a sub's hatch meets a structure. A facility part (#2381).

One shared scene for every dock: under a docking arm it faces down and the sub's dorsal hatch mates from below; on a lock
point (#2314) it would face up. A bolted steel flange on the structure, a short drum standing out from it, a rubber seal
ring on the drum's face round the clear bore, a lit ring outside the seal (its own node, `Lamp`, so a later behaviour can
light or darken it) and four guide lugs round the rim that lead the sub's hatch ring onto the seal. The seal face takes
both subs: the scout's roof insert (1.3 m across, `vehicles/scout/program.yaml`) seats on the seal ring, and the
workhorse's tower top (0.85 m radius, docs/sub_frame.md) covers it and fits between the lugs.

Frame (mm in the script, metres in the scene): the mount face on Z=0, centred on the origin, the mating face toward +Z
(the structure kit's socket frame: +Z out of the wall). The bore runs along Z. `Seal` is the centre of the seal's face,
where the sub's hatch ring comes to rest; `Hatch` is the bore's centre on the mount face, where the structure's own
hatch or shaft begins. Static; no script. The docking behaviour and the structure's hatch are other arcs.

The drum and lugs are painted orange (`control_interface`: a point of interaction, Tristan 2026-12-11) and the flange is
painted steel (`hull_metal`); both have a worn look fed by baked maps. The flange's is the sub hull's own paint
(`_wear_map`); the drum, lugs and seal use the cadkit looks. The game mesh stays the low-poly built
here: the maps (normal, AO, edge mask) are baked onto it from a high-poly of the same solids with every edge filleted
(HI_FILLET), by cadkit's map bake (docs/asset_process.md, 8.3). This is not the `bake=` option, which would re-mesh the
game GLB from the filleted shapes.
"""
import json
import math

import build123d as bd

from PIL import Image, ImageFilter

from cadkit import bake as bake_stage, blender_bake, drift
from cadkit import facility_checks as fc
from cadkit.solids import Solid, at, bbox_mm, box, expect, export_solids_glb, prism
from cadkit.library import note, out_dir, res, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "docking_collar", "facility_parts"
USES: list[str] = []
SIDES = 128                       # segments round each ring in the game mesh (the rings are true cylinders in CAD)
ROUND_TOL_MM, ROUND_ANG = 5.0, 4 * math.pi / SIDES   # tessellation of the rings: the angle sets the segment count (OCCT halves it)
BUDGET = 5200                     # approved above the facility_parts 2,000: four times the first build, for a round silhouette (Tristan 2026-12-11)

DORSAL_HATCH = 750.0              # the sub's dorsal hatch (sub_interior program: hatch_width_m)
SCOUT_INSERT_D = 1300.0           # the scout's roof insert (scout program: hatches.collar_diameter_m)
TOWER_TOP_D = 1700.0              # the workhorse's conning tower top (docs/sub_frame.md: 0.85 m radius)
CLEAR = 1100.0                    # the bore's clear diameter, as the air depot's collar
BORE_R = CLEAR / 2
DRUM_BORE_STEP = 15.0             # the drum's bore is this much wider than the flange's: a ledge, not two flush walls
FLANGE_R, FLANGE_T = 1100.0, 80.0
BODY_R, BODY_L = 950.0, 240.0     # the drum, standing BODY_L out from the flange
BODY_CHAMFER = 30.0
SEAL_R_IN, SEAL_R_OUT, SEAL_T = 580.0, 760.0, 25.0
LAMP_R_IN, LAMP_R_OUT, LAMP_T = 800.0, 880.0, 8.0
BOLTS, BOLT_R, BOLT_H, BOLT_AT = 12, 36.0, 26.0, 1030.0
LUGS, LUG_W, LUG_T, LUG_PROUD = 4, 240.0, 110.0, 80.0   # each stands LUG_PROUD past the drum's face
LUG_GAP = 20.0                    # between the tower top and each lug
HI_FILLET = 10.0                  # every edge of the high-poly the maps are baked from
# The edge mask, baked wide and soft as the sub's parts are (tools/template_fit/bake_parts_bpy.py), so the paint fades
# into worn metal over a few centimetres. cadkit's default is a hard 1 cm line, which on a part this size leaves next
# to no wear. The gain is higher than the sub's 3.5 because these edges are chamfered: a 45 degree edge turns the
# normal half as far as a square one, and must still pass the looks' edge_hi (0.55) on its crest.
EDGE_BAKE = ["--edge-radius", "0.04", "--edge-gain", "8"]
EDGE_GROW_PX, EDGE_BLUR_PX = 17, 7   # _soften_edges, in map pixels (about 1 per mm)


def ring(r_out: float, r_in: float, height: float, z: float, chamfer_top: float = 0.0):
    """A round ring along Z. A true cylinder, so the high-poly's fillets run only round its rims and the baked normals
    are clean; the game mesh gets SIDES segments from the tessellation (ROUND_ANG) and smooth shading."""
    low = (bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)
    outer = bd.Cylinder(r_out, height, align=low)
    if chamfer_top > 0:
        outer = bd.chamfer(outer.faces().sort_by(bd.Axis.Z)[-1].edges(), chamfer_top)
    return at(outer - at(bd.Cylinder(r_in, height + 2.0, align=low), z=-1.0), z=z)


def round_solid(shape, role: str) -> Solid:
    return Solid(shape, role, shading="smooth", crease_deg=30.0)


def solids() -> tuple[list[Solid], list[Solid]]:
    """The collar (flange, drum, seal, bolts, lugs) and, apart, the lit ring."""
    face = FLANGE_T + BODY_L
    flange = ring(FLANGE_R, BORE_R, FLANGE_T, 0.0)
    drum = ring(BODY_R, BORE_R + DRUM_BORE_STEP, BODY_L, FLANGE_T, chamfer_top=BODY_CHAMFER)
    seal = ring(SEAL_R_OUT, SEAL_R_IN, SEAL_T, face)
    lamp = ring(LAMP_R_OUT, LAMP_R_IN, LAMP_T, face)
    bolts = [at(prism(6, BOLT_R, BOLT_H), x=BOLT_AT * math.cos(a), y=BOLT_AT * math.sin(a), z=FLANGE_T)
             for a in (2 * math.pi * (i + 0.5) / BOLTS for i in range(BOLTS))]
    lug_in = TOWER_TOP_D / 2 + LUG_GAP
    lugs = [at(at(box(LUG_T, LUG_W, BODY_L + LUG_PROUD, chamfer_mm=18.0), x=lug_in + LUG_T / 2, z=FLANGE_T), rz=45.0 + 90.0 * i)
            for i in range(LUGS)]

    body = [round_solid(flange, "hull_metal"), round_solid(drum, "control_interface"), round_solid(seal, "trim_black")]
    body += [Solid(b, "infra_metal_light") for b in bolts] + [Solid(l, "control_interface") for l in lugs]
    lit = [round_solid(lamp, "infra_lamp_amber")]

    lo = [min(bbox_mm(s.shape)[0][i] for s in body + lit) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in body + lit) for i in range(3)]
    expect(abs(lo[2]) < 0.01, f"the flange's back is on the mount face at Z=0; got {lo[2]:.2f}")
    expect(abs(lo[0] + hi[0]) < 0.5 and abs(lo[1] + hi[1]) < 0.5, "centred on the bore's axis")
    expect(abs(hi[2] - (face + LUG_PROUD)) < 0.01, f"the lugs stand {LUG_PROUD:g} mm past the drum's face; got {hi[2] - face:.1f}")
    # The bore: it clears the stated diameter, which takes the dorsal hatch with the dock checks' margin.
    expect(2 * BORE_R >= CLEAR, f"the bore is {2 * BORE_R:.1f} mm across; the clear diameter is {CLEAR:g}")
    expect(BORE_R + DRUM_BORE_STEP < SEAL_R_IN, "the seal ring sits on the drum's face, outside its bore")
    expect(CLEAR >= DORSAL_HATCH + fc.COLLAR_MARGIN_MM,     # the rule of facility_checks.expect_collar_clear, for a part
           f"the {CLEAR:g} mm bore does not take the {DORSAL_HATCH:g} mm dorsal hatch with {fc.COLLAR_MARGIN_MM:g} mm margin")
    # The seal face: the scout's insert rim lands on the seal ring; the tower top covers the seal and fits between the lugs.
    expect(2 * SEAL_R_IN < SCOUT_INSERT_D < 2 * SEAL_R_OUT, f"the scout's {SCOUT_INSERT_D:g} mm insert rim lands on the seal ring")
    expect(TOWER_TOP_D >= 2 * SEAL_R_OUT, "the workhorse's tower top covers the seal ring")
    expect(lug_in >= TOWER_TOP_D / 2 + LUG_GAP - 0.01 and lug_in + LUG_T <= FLANGE_R + 60.0,
           "the lugs stand outside the tower top and on the flange")
    expect(SEAL_T > LAMP_T, "the seal stands prouder than the lit ring, so the hatch ring bears on rubber, not on the lamp")
    expect(LAMP_R_IN > SEAL_R_OUT and LAMP_R_OUT < BODY_R - BODY_CHAMFER, "the lit ring lies on the drum's face, outside the seal")
    expect(BOLT_AT - BOLT_R > BODY_R and BOLT_AT + BOLT_R < FLANGE_R, "the bolts sit on the flange, clear of the drum")
    return body, lit


def _soften_edges(d) -> None:
    """Close and soften the baked edge mask. Baked from the filleted high-poly, each edge comes out as two thin lines
    (the mask is zero along a fillet's middle, where the rounded normal is the true one) with a ragged outline. Grow
    them into one band, then blur it, so wear is widest on the crest and fades out over about 3 cm."""
    glb, dest = d / f"{SLUG}_body.glb", d / f"{SLUG}_body_edges.png"
    edges = Image.open(dest).convert("L")
    edges.filter(ImageFilter.MaxFilter(EDGE_GROW_PX)).filter(ImageFilter.GaussianBlur(EDGE_BLUR_PX)).save(dest, optimize=True)
    drift.stamp_map(dest, glb)


def _wear_map(d) -> None:
    """The flange wears as the sub's hull does (Tristan 2026-12-11): its material, materials/docking_collar_body_hull_metal.tres,
    is an instance of the shared grey coat look (assets/palette/looks/coat_grey.tres, the sub hull's paint) on
    edge_wear_paint.gdshader. That shader reads one map per part, R occlusion
    and G the convex-edge mask, so pack the two baked maps into it."""
    glb = d / f"{SLUG}_body.glb"
    ao = Image.open(d / f"{SLUG}_body_ao.png").convert("L")
    edges = Image.open(d / f"{SLUG}_body_edges.png").convert("L")
    dest = d / f"{SLUG}_body_wear.png"
    Image.merge("RGB", (ao, edges, Image.new("L", ao.size, 0))).save(dest, optimize=True)
    blender_bake.write_import(dest, normal=False)
    drift.stamp_map(dest, glb)
    note(dest)


def _review(d, face_m: float) -> None:
    c = [0.0, 0.0, face_m / 2]
    cams = [
        {"name": "three_quarter", "pos": [2.2, 1.6, 2.6], "look_at": c, "fov": 45.0},
        {"name": "face", "pos": [0.0, 0.0, 3.6], "look_at": c, "fov": 40.0},
        {"name": "side", "pos": [3.4, 0.0, 0.2], "look_at": c, "fov": 40.0},
        {"name": "back", "pos": [1.6, 1.2, -2.4], "look_at": c, "fov": 45.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    for n in (".gdignore", "cameras.json"):
        note(review / n)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    body, lit = solids()
    rep = export_solids_glb(body, d / f"{SLUG}_body.glb", "DockingCollarBody", smooth_tol_mm=ROUND_TOL_MM, smooth_ang=ROUND_ANG)
    lrep = export_solids_glb(lit, d / f"{SLUG}_lamp.glb", "DockingCollarLamp", smooth_tol_mm=ROUND_TOL_MM, smooth_ang=ROUND_ANG)
    hi, _ = bake_stage.filleted(body, HI_FILLET)
    high = bake_stage.write_high(hi, SLUG, f"{SLUG}_body")
    blender_bake.bake_maps(d / f"{SLUG}_body.glb", high, extra=EDGE_BAKE)
    _soften_edges(d)
    _wear_map(d)
    tris = rep["triangles"] + lrep["triangles"]
    expect(tris <= BUDGET, f"{tris} triangles; this collar's budget is {BUDGET}")
    face = FLANGE_T + BODY_L
    seal_z = (face + SEAL_T) / 1000
    s = Scene("DockingCollar", script=None)
    s.node("Body", instance=rep["glb"])
    s.node("Lamp", instance=lrep["glb"])
    s.node("Seal", type_="Marker3D", props={"transform": Xform(origin=(0.0, 0.0, seal_z))})
    s.node("Hatch", type_="Marker3D", props={"transform": Xform(origin=(0.0, 0.0, 0.0))})
    s.write(d / f"{SLUG}.tscn")
    _review(d, face / 1000)
    stand_out = face + LUG_PROUD
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "Docking collar, the mating ring of a closed dock: a bolted steel flange (2.2 m across) on the structure, an "
                   "orange-painted drum standing 0.32 m out (worn look, baked maps), a rubber seal ring round the 1.1 m clear bore, a lit amber ring outside the seal "
                   "(its own node, Lamp) and four guide lugs. Takes the workhorse's tower top and the scout's roof insert. "
                   "Static; no script. Place it facing down under a docking arm, or up on a lock point.",
        "tags": ["dock", "docking", "collar", "facility", "station", "sub", "hatch", "lamp", "static"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [2 * FLANGE_R, 2 * FLANGE_R],
        "stand_out_mm": stand_out,
        "mount": "the flange's back on Z=0, centred on the bore's axis, the mating face toward +Z (a structure kit socket's "
                 "frame); turn +Z down for a dock under an arm",
        "anchor": f"Seal (Marker3D) at the seal face's centre, (0, 0, {seal_z:g}): the sub's hatch ring rests there. Hatch "
                  "(Marker3D) at the origin: the structure's own hatch or shaft begins there",
        "panel_cutout": {"shape": "round", "diameter_mm": CLEAR, "note": "the structure's shaft behind the collar; the collar cuts nothing itself"},
        "keep_clear_mm": {"in_front": "the docked sub's hull envelope (facility_checks.expect_dock_envelope), its top on the Seal plane"},
        "clear_bore_mm": CLEAR,
        "seal_ring_mm": [2 * SEAL_R_IN, 2 * SEAL_R_OUT],
        "uses": USES,
        "triangle_budget": BUDGET,
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
