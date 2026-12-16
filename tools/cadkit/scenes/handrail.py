"""handrail: the reusable handrail as a facility part (M38.7, #2496), built with `cadkit.handrail` (M38.6).

The scene is one showcase run (every instance on a deck builds its own path with the builder; this is the reference for
how the parts look and are named): a wall return at the start, 2.0 m straight, a right-angle corner, a landing, a stair
slope (1.0 m rise over 1.6 m) and a landing, ending capped. Hexagonal tubes keep it inside the group's triangle budget.

Frame (mm in the script, metres in the scene): Y up, the run starting at the origin along +X, then turning to +Z.
Four nodes, one per named part, each its own GLB with its own
role: `TopRail` (`handrail_top`), `Posts` (`handrail_post`), `IntermediateRails` (`handrail_mid`), `KickPlate`
(`handrail_kick`). The yellow roles take the look `signal_yellow` once the parts are baked (not yet: no Blender on the
pipeline runner). Collision convention: one solid box per straight run of the rail path, from the floor to the rail top
and a little longer than the run, so it stops a fall and a capsule cannot catch on a tube. The boxes are in `Collision`
(a StaticBody3D), named `Box0` .. `BoxN`. Parameters in millimetres.
"""
import json
import math

import numpy as np

from cadkit.handrail import build_handrail
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb
from cadkit.library import note, out_dir, res, write_entry
from cadkit.tscn import Raw, Scene, Xform

SLUG, GROUP = "handrail", "facility_parts"
USES: list[str] = []
BUDGET = 2000
HEIGHT, PITCH = 1000.0, 1200.0
ROLES = {"top_rail": "handrail_top", "posts": "handrail_post", "intermediate_rails": "handrail_mid", "kick_plate": "handrail_kick"}
NODES = {"top_rail": "TopRail", "posts": "Posts", "intermediate_rails": "IntermediateRails", "kick_plate": "KickPlate"}
RUNS = {   # Z-up paths, mm; the builder's frame
    # One run: straight, a right-angle corner, then a landing, a 1.0 m rise over 1.6 m, and a landing.
    "run": dict(path=[(0, 0, 0), (2000, 0, 0), (2000, -1600, 0), (2000, -2200, 0), (2000, -3800, 1000), (2000, -4400, 1000)],
                start="wall_return", end="capped"),
}


def y_up(v) -> tuple[float, float, float]:
    """Builder frame (Z up) to the scene's (Y up; the builder's -Y is the scene's +Z)."""
    return (float(v[0]), float(v[2]), -float(v[1]))


def runs() -> dict:
    return {n: build_handrail(r["path"], height_mm=HEIGHT, post_pitch_mm=PITCH, intermediate_rails=2, kick_plate=True, sides=6,
                              start=r["start"], end=r["end"]) for n, r in RUNS.items()}


def checks(rails: dict) -> None:
    for name, h in rails.items():
        # The rail's centre line sits one rail radius (20 mm) under the stated height, normal to each run, flat or sloped.
        rail = [np.array(v) for v in h.top_rail_path]
        pts = [np.array(v, float) for v in RUNS[name]["path"]]
        n_front = 1 if RUNS[name]["start"] == "wall_return" else 0
        for k in range(len(pts) - 1):
            a, b = pts[k], pts[k + 1]
            d = (b - a) / np.linalg.norm(b - a)
            mid = rail[n_front + k] + (rail[n_front + k + 1] - rail[n_front + k]) / 2
            off = mid - a
            off = off - d * float(np.dot(off, d))          # the part of the offset normal to the run
            expect(abs(float(np.linalg.norm(off)) + 20.0 - HEIGHT) < 1.0,
                   f"{name}: run {k}: the top of the top rail is {HEIGHT:g} mm from the path, normal to it; got {np.linalg.norm(off) + 20.0:.1f}")
        bases = [np.array(b) for b in h.post_bases]
        expect(len(bases) >= 2, f"{name}: at least two posts")
        gaps = [float(np.linalg.norm(b - a)) for a, b in zip(bases, bases[1:])]
        expect(max(gaps) <= PITCH + 0.5, f"{name}: post gap {max(gaps):.1f} mm is over the pitch {PITCH:g} mm")
        expect(abs(h.post_length_mm + 20.0 - HEIGHT) < 0.01, f"{name}: a post is as tall as the rail centre line ({h.post_length_mm:g} mm)")
        expect(all(b.top >= HEIGHT - 0.01 for b in h.collision), f"{name}: collision reaches the rail top")
        expect(set(h.parts) == set(ROLES), f"{name}: the four named parts")


def _review(d) -> None:
    cams = [
        {"name": "three_quarter", "pos": [5.0, 3.0, -1.8], "look_at": [1.0, 0.7, 2.2], "fov": 55.0},
        {"name": "top", "pos": [1.0, 7.0, 2.4], "look_at": [1.0, 0.0, 2.2], "fov": 50.0},
        {"name": "stair", "pos": [4.6, 1.6, 3.4], "look_at": [2.0, 0.9, 3.4], "fov": 50.0},
        {"name": "corner", "pos": [4.0, 1.6, -1.2], "look_at": [2.0, 0.8, 0.5], "fov": 45.0},
    ]
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cams, indent=1) + "\n")
    for n in (".gdignore", "cameras.json"):
        note(review / n)


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    rails = runs()
    checks(rails)
    bases = [y_up(b) for h in rails.values() for b in h.post_bases]
    posts_m = Raw("PackedVector3Array(" + ", ".join(f"{v[0] / 1000:.5g}, {v[1] / 1000:.5g}, {v[2] / 1000:.5g}" for v in bases) + ")")
    s = Scene("Handrail", script=None, props={"metadata/post_pitch_m": PITCH / 1000, "metadata/post_bases_m": posts_m})
    tris = 0
    for part, node in NODES.items():
        solids = [Solid(at(h.parts[part].shape, rx=-90.0), ROLES[part]) for h in rails.values()]
        rep = export_solids_glb(solids, d / f"{SLUG}_{part}.glb", f"Handrail{node}")
        tris += rep["triangles"]
        s.node(node, instance=rep["glb"])
    expect(tris <= BUDGET, f"{tris} triangles for the run; the budget is {BUDGET}")
    s.node("Collision", type_="StaticBody3D")
    i = 0
    for name, h in rails.items():
        for b in h.collision:
            run, up = np.array(y_up(b.axes[0])), np.array(y_up(b.axes[2]))
            xf = Xform.frame(run, up, np.cross(run, up), tuple(v / 1000 for v in y_up(b.center)))
            sub = s.sub("BoxShape3D", f"box{i}", {"size": (b.size[0] / 1000, b.size[2] / 1000, b.size[1] / 1000)})
            s.node(f"Box{i}", parent="Collision", type_="CollisionShape3D", props={"shape": sub})
            s.set(f"Collision/Box{i}", transform=xf)
            i += 1
    s.write(d / f"{SLUG}.tscn")
    _review(d)
    write_entry(GROUP, SLUG, {
        "kind": "element",
        "summary": "Reference handrail: one run (wall return, straight, right-angle corner, landing, stair slope, landing, capped end) of "
                   "round tube rails, round posts with base flanges and a kick plate, 1.0 m high, posts every 1.2 m or less. Four "
                   "parts (TopRail, Posts, IntermediateRails, KickPlate), each with its own role (handrail_top, handrail_post, "
                   "handrail_mid, handrail_kick), so the look changes by role, never by the model. Signal yellow. For a real rail, "
                   "build the path with cadkit.handrail.build_handrail in the structure's own build script.",
        "tags": ["handrail", "railing", "rail", "deck", "stairs", "facility", "safety", "yellow", "static"],
        "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [2000.0, 4400.0],
        "stand_out_mm": HEIGHT,
        "mount": "the floor on Y=0; the rail runs along its path, the top rail's top at 1.0 m above the path",
        "collision": "one solid box per straight run (floor to rail top, run length plus 60 mm), in StaticBody3D `Collision`; "
                     "no collision on the tubes, so nothing catches a capsule",
        "uses": USES,
        "triangles": tris,
    })
    return {"slug": SLUG, "triangles": tris}
