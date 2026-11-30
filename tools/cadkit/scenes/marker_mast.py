"""marker_mast: the thin marker mast on a junction vault, with an amber strobe head. A facility part (docs/asset_process.md, 10.1).

Frame: the mast axis through the origin, base at Y=0. A small octagonal concrete footing, a slim steel shaft (radius
180 mm) and a strobe head on top: 400 mm tall, radius 300 mm, in its own GLB under its own `Strobe` node so a light
can be attached later. Three scenes, one per site height above the base: `marker_mast_field` 3.5 m,
`marker_mast_trunk` 6.1 m and `marker_mast_hub` 6.0 m; the strobe's top is the named height. Static; no script.
Parameters in millimetres.
"""
import json

from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb, prism
from cadkit.library import note, out_dir, res, write_entry
from cadkit.tscn import Scene

SLUG, GROUP = "marker_mast", "facility_parts"
USES: list[str] = []
HEIGHTS = {"field": 3500.0, "trunk": 6100.0, "hub": 6000.0}
MAST_R = 180.0
HEAD_H, HEAD_R = 400.0, 300.0
FOOT_R, FOOT_H = 320.0, 150.0
BUDGET = 800


def up(shape):
    """A prism built along +Z, stood up along +Y."""
    return at(shape, rx=-90.0)


def body_solids(height: float) -> list[Solid]:
    top = height - HEAD_H
    foot = up(prism(8, FOOT_R, FOOT_H, chamfer_top=20.0, rotation_deg=0.0))
    shaft = at(up(prism(8, MAST_R, top - FOOT_H + 10.0, rotation_deg=0.0)), y=FOOT_H - 10.0)
    collar = at(up(prism(8, MAST_R + 40.0, 80.0, chamfer_top=10.0, rotation_deg=0.0)), y=top - 80.0)
    return [Solid(foot, "concrete"), Solid(shaft.fuse(collar), "trim_black")]


def strobe_solids(height: float) -> list[Solid]:
    base = at(up(prism(8, HEAD_R, 120.0, chamfer_top=10.0, rotation_deg=0.0)), y=height - HEAD_H)
    lens = at(up(prism(8, HEAD_R - 40.0, HEAD_H - 120.0, chamfer_top=25.0, rotation_deg=0.0)), y=height - HEAD_H + 120.0)
    return [Solid(base, "trim_black"), Solid(lens, "infra_lamp_amber")]


def checks(name: str, body: list[Solid], strobe: list[Solid]) -> None:
    h = HEIGHTS[name]
    solids = body + strobe
    lo = [min(bbox_mm(s.shape)[0][i] for s in solids) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in solids) for i in range(3)]
    expect(abs(lo[1]) < 0.01, f"{name}: mast sits on Y=0; lowest point Y={lo[1]:.2f} mm")
    expect(abs(hi[1] - h) < 0.01, f"{name}: height {h:g} mm; got {hi[1]:.2f}")
    slo, shi = bbox_mm(body[1].shape)
    expect(abs(shi[0] - (MAST_R + 40.0)) < 20.0 and abs(slo[0] + (MAST_R + 40.0)) < 20.0,
           f"{name}: shaft radius {MAST_R:g} mm (collar +40) ; got X {slo[0]:.1f}..{shi[0]:.1f}")
    expect(abs(bbox_mm(prism(8, MAST_R, 10.0, rotation_deg=0.0))[1][0] - MAST_R) < 0.01, f"mast radius {MAST_R:g} mm")
    elo, ehi = bbox_mm(strobe[0].shape)
    expect(abs(ehi[0] - HEAD_R) < 0.01 and abs(elo[0] + HEAD_R) < 0.01, f"{name}: strobe head radius {HEAD_R:g} mm; got X {elo[0]:.1f}..{ehi[0]:.1f}")
    expect(abs(elo[1] - (h - HEAD_H)) < 0.01, f"{name}: strobe head is {HEAD_H:g} mm tall, starting at {h - HEAD_H:g}; got {elo[1]:.2f}")
    expect(abs(lo[0] + hi[0]) < 0.01 and abs(lo[2] + hi[2]) < 0.01, f"{name}: axis through the origin")
    expect(len(body[1].shape.solids()) == 1, f"{name}: shaft and collar are one solid")


def _review(d) -> None:
    cams = [
        {"name": "full", "pos": [0.0, 3.0, 11.0], "look_at": [0.0, 3.0, 0.0], "fov": 45.0},
        {"name": "three_quarter", "pos": [5.0, 5.0, 7.0], "look_at": [0.0, 3.2, 0.0], "fov": 45.0},
        {"name": "strobe", "pos": [1.8, 6.6, 2.4], "look_at": [0.0, 5.9, 0.0], "fov": 40.0},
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
    for name, h in HEIGHTS.items():
        body, strobe = body_solids(h), strobe_solids(h)
        checks(name, body, strobe)
        rb = export_solids_glb(body, d / f"{SLUG}_{name}_body.glb", f"MarkerMast{name.title()}Body")
        rs = export_solids_glb(strobe, d / f"{SLUG}_{name}_strobe.glb", f"MarkerMast{name.title()}Strobe")
        t = rb["triangles"] + rs["triangles"]
        expect(t < BUDGET, f"{name}: {t} triangles; the budget is under {BUDGET}")
        tris = max(tris, t)
        s = Scene("MarkerMast" + name.title(), script=None)
        s.node("Body", instance=rb["glb"])
        s.node("Strobe", instance=rs["glb"])
        s.write(d / f"{SLUG}_{name}.tscn")
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "Marker mast on a junction vault: a thin mast (radius 0.18 m) on a small footing with an amber strobe head "
                   "(0.4 m tall, radius 0.3 m) at the top, in its own node `Strobe` so a light can be attached later. Three "
                   "scenes by site height above the base: marker_mast_field 3.5 m, marker_mast_trunk 6.1 m, marker_mast_hub 6.0 m. "
                   "Static; no script.",
        "tags": ["mast", "marker", "strobe", "junction", "facility", "static", "amber"],
        "scene": res(d / f"{SLUG}_trunk.tscn"),
        "variants": {n: res(d / f"{SLUG}_{n}.tscn") for n in HEIGHTS},
        "footprint_mm": [2 * FOOT_R, 2 * FOOT_R],
        "stand_out_mm": 0.0,
        "mount": "base at Y=0, mast axis through the origin; stands on the vault's roof",
        "anchor": "Strobe (node) at the top of the mast; its top is the site height",
        "uses": USES,
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
