"""digital_gauge: the housing of the round digital gauge (`DigitalGauge`, src/interact/digital_gauge.gd).

A modern, overbuilt instrument: a chunky dark round bezel round a recessed screen disc, on a dark backing. Its own
housing (not the multidisplay's 244 to 271 mm plate), so it can stack over the noise repeater. Shape only; what the
screen shows is exports on the `Screen` node.

Reference size: radius 100 mm, and the same mount as `gauge`: back on Z = -10 mm, face on Z = 0, bezel front at
Z = +14 mm at most. The instance scales X and Y by radius / 0.1 and leaves Z alone, so it swaps in for a `gauge`
without moving the facet anchor.
"""
from cadkit.solids import Solid, at, prism, expect, expect_in_front, bbox_mm, export_solids_glb
from cadkit.library import out_dir, res, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "digital_gauge", "kit"
USES: list[str] = []
R = 100.0
SIDES = 32
BACK_Z = -10.0
GAUGE_RIM_OUT, GAUGE_STAND_OUT = 1.12 * R, 14.0     # the `gauge` bezel size and stand-out this swaps in for
RIM_OUT, RIM_IN, RIM_FRONT, RIM_CHAMFER = 1.10 * R, 0.96 * R, 13.0, 4.0
DISC_R, DISC_FRONT = 0.96 * R, 6.0                  # the recessed screen disc, below the bezel's front
SCREEN_D_MM = 2 * 0.94 * R                          # the quad: clear of the bezel by 2 mm of its inner radius
SCREEN_GAP = 0.3                                    # the quad floats this far in front of the disc


def solids() -> list[Solid]:
    back = at(prism(SIDES, RIM_IN + 2, -BACK_Z - 1.0), z=BACK_Z)                 # stops 1 mm under Z=0
    rim = at(prism(SIDES, RIM_OUT, RIM_FRONT - BACK_Z, chamfer_top=RIM_CHAMFER)
             - prism(SIDES, RIM_IN, RIM_FRONT - BACK_Z), z=BACK_Z)
    disc = at(prism(SIDES, DISC_R, DISC_FRONT + 1.0), z=-1.0)
    lo, hi = bbox_mm(rim)
    dlo, dhi = bbox_mm(disc)
    expect(abs(lo[2] - BACK_Z) < 0.01, "bezel starts at the mount face, 10 mm behind the origin")
    expect(dhi[0] <= RIM_IN + 0.01, "the screen disc fits the bezel")
    expect(SCREEN_D_MM / 2 < RIM_IN, "the screen quad is clear of the bezel")
    expect(dhi[2] < hi[2] and dhi[2] + SCREEN_GAP < hi[2], "the screen is recessed below the bezel's front")
    expect(hi[2] <= GAUGE_STAND_OUT + 0.01, f"stands {hi[2]:.1f} mm out; the gauge's is {GAUGE_STAND_OUT:.0f}")
    expect(hi[0] <= GAUGE_RIM_OUT + 0.01, "footprint within the gauge bezel at the same radius")
    expect(bbox_mm(back)[1][2] < 0, "the backing stops under Z=0")
    return [Solid(back, "trim_black"), Solid(rim, "trim_black"), Solid(disc, "readout_face")]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    sol = solids()
    rep = export_solids_glb(sol, d / f"{SLUG}_housing.glb", "DigitalGaugeHousing")
    tris = rep["triangles"]
    expect(tris <= 1500, f"{tris} triangles; kit budget 1500")
    s = Scene("DigitalGauge")
    s.node("Housing", instance=rep["glb"])
    s.node("Screen", type_="MeshInstance3D", script="res://src/interact/digital_gauge.gd",
           props={"transform": Xform(origin=(0, 0, (DISC_FRONT + SCREEN_GAP) / 1000)),
                  "screen_diameter": SCREEN_D_MM / 1000})
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {
        "kind": "display",
        "summary": "Round digital gauge: chunky dark bezel round a recessed screen, on a dark backing. Swaps in for a "
                   "`gauge` at the same mount. The Screen node is a DigitalGauge.",
        "tags": ["gauge", "digital", "display", "round", "screen", "instrument"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": "DigitalGauge", "node": "Screen",
                      "reads": "readout(name) on the first node in source_group"},
        "footprint_mm": [2 * RIM_OUT, 2 * RIM_OUT],
        "stand_out_mm": RIM_FRONT,
        "extent_radii": {"bezel": RIM_OUT / R, "screen": SCREEN_D_MM / 2 / R},
        "depth_mm": {"behind_origin": -BACK_Z, "in_front_of_origin": RIM_FRONT},
        "mount": "as `gauge`: face on Z=0 centred on the origin, toward +Z; the back is 10 mm behind the origin at every radius",
        "set_on_instance": {
            "radius": "m; scale X and Y of the root by radius / 0.1 (reference 0.1 m); Z is left alone",
            "Screen:version, value, value2": "what the hand, ring and outer line show (DigitalGaugeValue)",
            "Screen:title, label, label2": "the text",
            "Screen:source_group": "where the readouts come from",
            "Screen:hand_swatch, line_swatch, ring_on_swatch, ring_off_swatch, inner_ring_on_swatch, inner_ring_off_swatch": "colours",
        },
        "uses": list(USES),
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
