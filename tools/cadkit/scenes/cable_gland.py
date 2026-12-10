"""cable_gland: a heavy cable gland, where an armoured cable enters a vault's wall. A facility part (docs/asset_process.md, 10.1).

A "top hat" lying on its side (#2309): a brim flush against the vault wall and a body standing out from it, square to the
wall, with a steel clamp ring at its mouth. The cable's plug sits in the mouth and tapers into the cable. Sized from the
cable gauge table (assets/network/cable_gauges.json) for each of the three sizes (field, trunk, hub, one per junction
size): the plug is twice the cable's diameter and the gland body 1.2 times the plug's (Tristan). Frame: the wall at Z=0,
the gland standing out along +Z, the seabed at Y=0, centred on X; the axis is just high enough for the brim to clear the
seabed. The plug is its own node, `Plug`, so a gland without a line can hide it. The `Cable` Marker3D is the plug's end on
the axis, where the cable leaves level along +Z and eases down to the seabed. Static; no script. Parameters in millimetres.
"""
import json

from cadkit import cable_gauges
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, prism
from cadkit.library import note, out_dir, res, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "cable_gland", "facility_parts"
USES: list[str] = []
SIZES = ("field", "trunk", "hub")   # one per junction size, each carrying that size's cable gauge
PLUG_FACTOR = 2.0          # plug diameter over the cable's (Tristan, #2309)
GLAND_FACTOR = 1.2         # gland body diameter over the plug's (Tristan, #2309)
BRIM_FACTOR = 1.35         # brim (wall flange) radius over the body's
BRIM_T_FACTOR = 0.25       # brim thickness over the body radius
BODY_FACTOR = 1.2          # body length over its radius
RING_FACTOR = 1.08         # clamp ring radius over the body's, at the mouth
RING_L_FACTOR = 1.0 / 5.0  # clamp ring length over the body radius (a fifth)
PLUG_IN_FACTOR = 0.25      # how far the plug sits inside the mouth, over the plug radius
PLUG_OUT_FACTOR = 1.2      # how far it stands out of the mouth, over the plug radius
TAPER = 0.9                # how much of the step from plug to cable the plug's end chamfer takes
CLEAR = 40.0               # the brim's lowest point above the seabed
SIDES = 16
BUDGET = 1000


def up(shape):
    return at(shape, rx=-90.0)


def dims(name: str) -> dict:
    """Every size of the gland for one gauge, mm: radii, lengths, the axis height and the mouth and tip along +Z."""
    cable_r = cable_gauges.diameter_mm(name) / 2.0
    plug_r = PLUG_FACTOR * cable_r
    body_r = GLAND_FACTOR * plug_r
    brim_r = BRIM_FACTOR * body_r
    brim_t = BRIM_T_FACTOR * body_r
    mouth = brim_t + BODY_FACTOR * body_r
    return {"cable_r": cable_r, "plug_r": plug_r, "body_r": body_r, "brim_r": brim_r, "brim_t": brim_t,
            "axis_y": brim_r + CLEAR, "mouth": mouth, "tip": mouth + PLUG_OUT_FACTOR * plug_r}


def solids_for(name: str) -> tuple[list[Solid], list[Solid]]:
    """The gland (brim, body, clamp ring) and, apart, the plug on the cable's end that sits in its mouth."""
    d = dims(name)
    y = d["axis_y"]
    sides = cable_gauges.sides(name)
    ring_l = RING_L_FACTOR * d["body_r"]
    brim = at(prism(SIDES, d["brim_r"], d["brim_t"], rotation_deg=0.0), y=y)
    body = at(prism(SIDES, d["body_r"], d["mouth"] - d["brim_t"] - ring_l, rotation_deg=0.0), y=y, z=d["brim_t"])
    ring = at(prism(SIDES, RING_FACTOR * d["body_r"], ring_l, chamfer_top=0.3 * ring_l, rotation_deg=0.0),
              y=y, z=d["mouth"] - ring_l)
    plug_in = d["mouth"] - PLUG_IN_FACTOR * d["plug_r"]
    plug = at(prism(sides, d["plug_r"], d["tip"] - plug_in, chamfer_top=TAPER * (d["plug_r"] - d["cable_r"]),
                    rotation_deg=0.0), y=y, z=plug_in)
    return ([Solid(brim, "concrete_dark"), Solid(body, "concrete"), Solid(ring, "infra_metal")],
            [Solid(plug, "trim_black")])


def corner_span(solid: Solid) -> float:
    """Corner-to-corner width of a prism laid along Z: the larger of its X and Y extents."""
    lo, hi = bbox_mm(solid.shape)
    return max(hi[0] - lo[0], hi[1] - lo[1])


def checks(name: str, gland: list[Solid], plug: list[Solid]) -> None:
    d = dims(name)
    lo = [min(bbox_mm(s.shape)[0][i] for s in gland + plug) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in gland + plug) for i in range(3)]
    expect(abs(lo[2]) < 0.01, f"{name}: the brim's back is flush on the wall at Z=0; got {lo[2]:.2f}")
    expect(abs(lo[1] - CLEAR) < 0.5, f"{name}: the brim clears the seabed by {CLEAR:g} mm; got {lo[1]:.2f}")
    expect(abs(hi[2] - d["tip"]) < 0.01, f"{name}: the plug ends at the Cable tip, {d['tip']:.1f} mm out; got {hi[2]:.2f}")
    expect(abs(lo[0] + hi[0]) < 0.01, f"{name}: centred on X")
    plo, phi = bbox_mm(plug[0].shape)
    expect(abs((plo[1] + phi[1]) / 2.0 - d["axis_y"]) < 0.01, f"{name}: the plug is on the gland's axis")
    cable = cable_gauges.diameter_mm(name)
    expect(abs(corner_span(plug[0]) - PLUG_FACTOR * cable) < 0.01,
           f"{name}: plug {corner_span(plug[0]):.1f} mm across, {PLUG_FACTOR:g} x the {cable:g} mm cable")
    body = corner_span(gland[1])
    expect(abs(body - GLAND_FACTOR * corner_span(plug[0])) < 0.01,
           f"{name}: gland body {body:.1f} mm across, {GLAND_FACTOR:g} x the plug")


def _review(d) -> None:
    cams = [
        {"name": "three_quarter", "pos": [1.6, 1.1, 2.2], "look_at": [0.0, 0.4, 0.5], "fov": 45.0},
        {"name": "side", "pos": [3.0, 0.5, 0.5], "look_at": [0.0, 0.4, 0.5], "fov": 40.0},
        {"name": "front", "pos": [0.0, 0.5, 3.0], "look_at": [0.0, 0.4, 0.0], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    for n in (".gdignore", "cameras.json"):
        note(review / n)


def build() -> dict:
    d_out = out_dir(GROUP, SLUG)
    sizes, tris = {}, {}
    for name in SIZES:
        d = dims(name)
        gland, plug = solids_for(name)
        checks(name, gland, plug)
        title = f"CableGland{name.title()}"
        rep = export_solids_glb(gland, d_out / f"{SLUG}_{name}.glb", title)
        prep = export_solids_glb(plug, d_out / f"{SLUG}_{name}_plug.glb", f"{title}Plug")
        total = rep["triangles"] + prep["triangles"]
        expect(total < BUDGET, f"{name}: {total} triangles; budget under {BUDGET}")
        s = Scene(title, script=None)
        s.node("Body", instance=rep["glb"])
        s.node("Plug", instance=prep["glb"])
        s.node("Cable", type_="Marker3D", props={"transform": Xform(origin=(0.0, d["axis_y"] / 1000, d["tip"] / 1000))})
        s.write(d_out / f"{SLUG}_{name}.tscn")
        sizes[name] = {"scene": res(d_out / f"{SLUG}_{name}.tscn"), "radius_mm": round(d["brim_r"], 2),
                       "footprint_mm": [round(2 * d["brim_r"], 2), round(d["tip"], 2)],
                       "cable_exit_mm": [0.0, round(d["axis_y"], 2), round(d["tip"], 2)], "triangles": total}
        tris[name] = total
    _review(d_out)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "Heavy cable gland on a vault wall: a top hat on its side, its brim flush on the wall and its body square to "
                   "it, a steel clamp ring at the mouth and the cable's plug (2 x the cable, the body 1.2 x the plug) in it. "
                   "Three sizes from the cable gauge table: field, trunk, hub. Static; no script. Plug is its own node; Cable "
                   "is the plug's end (sizes.*.cable_exit_mm).",
        "tags": ["cable", "gland", "vault", "facility", "concrete", "static"],
        "scene": sizes["trunk"]["scene"],
        "sizes": sizes,
        "footprint_mm": sizes["hub"]["footprint_mm"],
        "stand_out_mm": sizes["hub"]["cable_exit_mm"][2],
        "mount": "on a vault wall: the origin on the wall at the seabed, +Z out along the wall's normal; radius_mm is the brim's",
        "anchor": "Cable (Marker3D) at the plug's end on the axis, (0, axis height, tip) per size (sizes.*.cable_exit_mm): the "
                  "cable leaves it level along +Z",
        "uses": USES,
        "triangles": max(tris.values()),
    })
    return {"slug": SLUG, "triangles": tris}
