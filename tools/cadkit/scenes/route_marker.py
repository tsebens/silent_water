"""route_marker: a small concrete post with a lamp, 1.3 m tall. A facility part (docs/asset_process.md, 10.1).

Frame: the post axis through the origin, floor at Y=0. An octagonal concrete foot (radius 250 mm, the program's marker
radius), a slim concrete shaft, and a dark lamp housing on top with the lamp inside it. The lamp is its own GLB under
its own `Lamp` node so the network's marker relight can recolour it. Two scenes share the body: `route_marker_amber`
(live line, role `infra_lamp_amber`, swatch `light_infra_amber`) and `route_marker_red` (dead, `infra_lamp_red`, swatch
`light_infra_red`). Static; no script. Parameters in millimetres.
"""
import json

from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, prism
from cadkit.library import note, out_dir, res, write_entry
from cadkit.tscn import Scene

SLUG, GROUP = "route_marker", "facility_parts"
USES: list[str] = []
HEIGHT, RADIUS = 1300.0, 250.0
FOOT_H = 120.0
SHAFT_R = 90.0
HOUSING_R, HOUSING_H = 150.0, 200.0
LAMP_R, LAMP_H = 110.0, 130.0
HOUSING_Y = HEIGHT - HOUSING_H - 40.0       # housing bottom; the lamp lens stands 40 mm out of its top
LAMP_Y = HEIGHT - LAMP_H
BUDGET = 500
VARIANTS = {"amber": "infra_lamp_amber", "red": "infra_lamp_red"}


def up(shape):
    """A prism built along +Z, stood up along +Y."""
    return at(shape, rx=-90.0)


def body_solids() -> list[Solid]:
    foot = up(prism(8, RADIUS, FOOT_H, chamfer_top=15.0, rotation_deg=0.0))
    shaft = at(up(prism(8, SHAFT_R, HOUSING_Y - FOOT_H + 10.0, rotation_deg=0.0)), y=FOOT_H)
    housing = at(up(prism(8, HOUSING_R, HOUSING_H - 40.0, chamfer_top=10.0, rotation_deg=0.0)), y=HOUSING_Y)
    return [Solid(foot.fuse(shaft), "concrete"), Solid(housing, "trim_black")]


def lamp_solids(role: str) -> list[Solid]:
    return [Solid(at(up(prism(8, LAMP_R, LAMP_H, chamfer_top=12.0, rotation_deg=0.0)), y=LAMP_Y), role)]


def checks(body: list[Solid], lamp: list[Solid]) -> None:
    solids = body + lamp
    lo = [min(bbox_mm(s.shape)[0][i] for s in solids) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in solids) for i in range(3)]
    expect(abs(lo[1]) < 0.01, f"post sits on Y=0; the lowest point is Y={lo[1]:.2f} mm")
    expect(abs(hi[1] - HEIGHT) < 20.0, f"height {HEIGHT:g} mm within 20; got {hi[1]:.2f}")
    expect(abs(hi[0] - RADIUS) < 20.0 and abs(lo[0] + RADIUS) < 20.0 and abs(hi[2] - RADIUS) < 20.0 and abs(lo[2] + RADIUS) < 20.0,
           f"radius {RADIUS:g} mm within 20; got X {lo[0]:.1f}..{hi[0]:.1f}, Z {lo[2]:.1f}..{hi[2]:.1f}")
    expect(abs(lo[0] + hi[0]) < 0.01 and abs(lo[2] + hi[2]) < 0.01, "post axis through the origin")
    expect(len(body[0].shape.solids()) == 1, "foot and shaft are one solid")
    llo, lhi = bbox_mm(lamp[0].shape)
    expect(lhi[1] > bbox_mm(body[1].shape)[1][1], "the lamp stands proud of its housing so it reads from the side")
    expect(llo[1] >= HOUSING_Y, "the lamp sits in the housing, not below it")


def _review(d) -> None:
    cams = [
        {"name": "front", "pos": [0.0, 0.8, 3.0], "look_at": [0.0, 0.65, 0.0], "fov": 40.0},
        {"name": "three_quarter", "pos": [1.8, 1.4, 2.2], "look_at": [0.0, 0.7, 0.0], "fov": 40.0},
        {"name": "lamp", "pos": [0.9, 1.5, 1.2], "look_at": [0.0, 1.2, 0.0], "fov": 40.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    for n in (".gdignore", "cameras.json"):
        note(review / n)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    body = body_solids()
    rb = None
    tris = 0
    reports = {}
    for name, role in VARIANTS.items():
        lamp = lamp_solids(role)
        checks(body, lamp)
        rb = export_solids_glb(body, d / f"{SLUG}_body.glb", "RouteMarkerBody")
        rl = export_solids_glb(lamp, d / f"{SLUG}_lamp_{name}.glb", f"RouteMarkerLamp{name.title()}")
        reports[name] = rl
        t = rb["triangles"] + rl["triangles"]
        expect(t < BUDGET, f"{name}: {t} triangles; the budget is under {BUDGET}")
        tris = max(tris, t)
        s = Scene("RouteMarker" + name.title(), script=None)
        s.node("Body", instance=rb["glb"])
        s.node("Lamp", instance=rl["glb"])
        s.write(d / f"{SLUG}_{name}.tscn")
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "Route marker: a 1.3 m concrete post (octagonal foot, radius 0.25 m) with a lamp on top. Two scenes: "
                   "route_marker_amber (live line, palette role infra_lamp_amber, swatch light_infra_amber) and "
                   "route_marker_red (dead line, infra_lamp_red, light_infra_red). The lamp is its own node, `Lamp`, "
                   "so the marker relight can recolour it. Static; no script; made to be instanced about 21 times.",
        "tags": ["marker", "post", "lamp", "route", "facility", "static", "amber", "red"],
        "scene": res(d / f"{SLUG}_amber.tscn"),
        "variants": {n: res(d / f"{SLUG}_{n}.tscn") for n in VARIANTS},
        "footprint_mm": [2 * RADIUS, 2 * RADIUS],
        "stand_out_mm": 0.0,
        "mount": "floor at Y=0, post axis through the origin",
        "anchor": "Lamp (node) on top of the post",
        "uses": USES,
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
