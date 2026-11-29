"""sensor_post: a seabed sensor post, 5.0 m tall. A facility part (docs/asset_process.md, 10.1).

Frame: the post axis through the origin (centred on X, Z=0), floor at Y=0, the pod face toward +Z. An octagonal concrete
foot (radius 1.5 m, 0.3 m high), a ribbed concrete shaft (radius 0.9 m over its ribs), and a dark sensor head on top, so
the whole post is 5.0 m tall. The pod housing is flush: a flat-faced block on the shaft whose face lies on the plane
z = +0.9, so nothing stands out past z = +0.9. It instances `service_hatch` there, its outer face on that plane and its
`Centre` at y = 1.4 m. The `PodHatch` Marker3D is the hatch centre on its outer face, (0, 1.4, 0.9). No script.
Parameters in millimetres.
"""
import json

from cadkit.solids import Solid, at, bbox_mm, box, expect, export_solids_glb, prism
from cadkit.library import entry, note, out_dir, res, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "sensor_post", "facility_parts"
USES: list[str] = ["service_hatch"]
HEIGHT = 5000.0
FOOT_R, FOOT_H = 1500.0, 300.0
SHAFT_R, CORE_R = 900.0, 840.0            # shaft radius over the ribs; the core inside them
HEAD_H = 400.0
SHAFT_TOP = HEIGHT - HEAD_H
RIB_W = 70.0
POD_W, POD_H, POD_Y = 1200.0, 1000.0, 1400.0   # pod housing block; its face is the plane z = SHAFT_R
HATCH_Y = 1400.0
BUDGET = 2000


def up(shape):
    """A prism built along +Z, stood up along +Y."""
    return at(shape, rx=-90.0)


def post_solids() -> tuple[list[Solid], object]:
    foot = up(prism(8, FOOT_R, FOOT_H, rotation_deg=0.0))
    core = at(up(prism(16, CORE_R, SHAFT_TOP - FOOT_H, rotation_deg=0.0)), y=FOOT_H)
    rib_h = SHAFT_TOP - FOOT_H
    ribs = [at(at(box(RIB_W, rib_h, SHAFT_R - CORE_R + 20.0), y=FOOT_H + rib_h / 2, z=CORE_R - 20.0), ry=a)
            for a in range(0, 360, 45)]
    shaft = core.fuse(*ribs)
    pod = at(box(POD_W, POD_H, SHAFT_R), y=POD_Y)
    head = at(up(prism(8, 700.0, 300.0, rotation_deg=0.0)), y=SHAFT_TOP)
    cap = at(up(prism(8, 420.0, HEAD_H - 300.0, chamfer_top=20.0, rotation_deg=0.0)), y=SHAFT_TOP + 300.0)
    solids = [Solid(foot, "concrete_dark"), Solid(shaft.fuse(pod), "concrete"),
              Solid(head, "trim_black"), Solid(cap, "infra_metal")]
    return solids, shaft


def checks(solids: list[Solid], shaft, hatch: dict) -> None:
    lo = [min(bbox_mm(s.shape)[0][i] for s in solids) for i in range(3)]
    hi = [max(bbox_mm(s.shape)[1][i] for s in solids) for i in range(3)]
    expect(abs(lo[1]) < 0.01, f"grounded on Y=0; the lowest point is Y={lo[1]:.2f} mm")
    expect(abs(hi[1] - HEIGHT) < 0.01, f"total height {HEIGHT:g} mm; got {hi[1]:.2f}")
    flo, fhi = bbox_mm(solids[0].shape)
    expect(abs(fhi[0] - FOOT_R) < 0.01 and abs(flo[0] + FOOT_R) < 0.01 and abs(fhi[2] - FOOT_R) < 0.01,
           f"foot radius {FOOT_R:g} mm; got X {flo[0]:.1f}..{fhi[0]:.1f}")
    expect(abs(fhi[1] - FOOT_H) < 0.01, f"foot {FOOT_H:g} mm high; got {fhi[1]:.2f}")
    slo, shi = bbox_mm(shaft)
    expect(abs(shi[0] - SHAFT_R) < 0.01 and abs(slo[0] + SHAFT_R) < 0.01 and abs(slo[2] + SHAFT_R) < 0.01,
           f"shaft radius {SHAFT_R:g} mm; got X {slo[0]:.1f}..{shi[0]:.1f}, Z {slo[2]:.1f}..{shi[2]:.1f}")
    above = [bbox_mm(s.shape)[1][2] for s in solids[1:]]
    expect(abs(max(above) - SHAFT_R) < 0.01, f"above the foot nothing is in front of z={SHAFT_R:g} mm except the hatch; got Z={max(above):.2f}")
    expect(abs(lo[0] + hi[0]) < 0.01, "centred on X")
    expect(hatch["stand_out_mm"] == 0.0, "the hatch's outer face is on its frame plane, so it adds nothing past z=0.9")
    pod = bbox_mm(solids[1].shape)
    expect(pod[0][1] <= HATCH_Y - 400.0 + 0.01 and pod[1][1] >= HATCH_Y + 400.0, "the pod housing covers the hatch's height")
    expect(POD_W / 2 >= 500.0, "the pod housing is wider than the hatch")
    expect(len(solids[1].shape.solids()) == 1, "shaft, ribs and pod housing are one solid")


def _review(d) -> None:
    c = [0.0, 1.4, 0.0]
    cams = [
        {"name": "pod_face", "pos": [0.0, 1.5, 3.4], "look_at": c, "fov": 40.0},
        {"name": "three_quarter", "pos": [4.5, 2.6, 6.5], "look_at": [0.0, 2.2, 0.0], "fov": 45.0},
        {"name": "head", "pos": [3.0, 5.6, 3.5], "look_at": [0.0, 4.6, 0.0], "fov": 40.0},
        {"name": "side", "pos": [8.0, 2.5, 0.0], "look_at": [0.0, 2.5, 0.0], "fov": 45.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    for n in (".gdignore", "cameras.json"):
        note(review / n)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    hatch = entry("service_hatch")
    solids, shaft = post_solids()
    checks(solids, shaft, hatch)
    r = export_solids_glb(solids, d / f"{SLUG}_body.glb", "SensorPostBody")
    tris = r["triangles"] + hatch["triangles"]
    expect(tris <= BUDGET, f"{tris} triangles including the hatch; facility_parts budget {BUDGET}")
    s = Scene("SensorPost", script=None)
    s.node("Body", instance=r["glb"])
    s.node("Hatch", instance=hatch["scene"],
           props={"transform": Xform(origin=(0.0, (HATCH_Y - 400.0) / 1000, SHAFT_R / 1000))})
    s.node("PodHatch", type_="Marker3D", props={"transform": Xform(origin=(0.0, HATCH_Y / 1000, SHAFT_R / 1000))})
    s.write(d / f"{SLUG}.tscn")
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "Seabed sensor post, 5.0 m tall: octagonal concrete foot (radius 1.5 m), ribbed concrete shaft (radius 0.9 m), "
                   "dark sensor head, and a flush pod housing carrying a service_hatch at y = 1.4 m. Static; no script. "
                   "PodHatch is the hatch centre on its outer face, (0, 1.4, 0.9).",
        "tags": ["sensor", "post", "mast", "facility", "concrete", "hatch", "static"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [2 * FOOT_R, 2 * FOOT_R],
        "stand_out_mm": 0.0,
        "mount": "floor at Y=0, post axis through the origin, pod face toward +Z; above the 0.3 m foot nothing past z=+0.9",
        "anchor": "PodHatch (Marker3D) at (0, 1.4, 0.9), the hatch centre on its outer face",
        "uses": USES,
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
