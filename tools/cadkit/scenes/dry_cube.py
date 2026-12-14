"""dry_cube: the shared access cube (concept #1052, draft #1007; program `access_cube/program.yaml`).

The scene keeps the name `dry_cube` so the sites that instance it do not churn. A ribbed concrete cube about
4 x 3 x 3 m with a diver's lock 1.5 x 2 x 2.5 m on its +X side. The program's heights include its 0.5 m plinth, which
the sites add; this scene's floor is at Y=0.

The exterior is the baked model (`shell/access_cube.tscn`, #2403): modelled in kiln with the structure kit and baked
to worn concrete and steel (`tools/kiln_kit/`: `structures/access_cube.kiln.js`, see its README). This script checks
the baked shell against the program's sizes and places the two shared parts on it:
- `DockingCollar` (`facility_parts/docking_collar`) on the roof seat, facing up. Its seal face, where the sub's hatch
  ring rests, is 3.345 m above the floor (the program's saddle top is 3.35 m).
- `LockHatch` (`panels/capsule_wall_hatch`, hinge on the left) on the opening in the lock's outer wall, scaled up so
  its clear opening takes a suited diver (`DIVER_CLEAR`: 1.0 x 2.0 m, from the part's 0.6 x 1.2 m); the leaf swings
  into the lock's pocket. The scale is the instance's: the shared part is not changed.

The shell is solid: there is no interior yet (it is a later arc). The interior's anchors (`console`, `breakers`,
`data_coil`, `locker`, `chamber`) stay where the first cube had them, so the sites' objectives keep their places.
`shell_slab/access_cube_slab.tscn` is the same shell on its own 0.5 m slab; `plinth/access_cube_plinth.tscn` is that slab alone, for a
site that instances this scene (the automated lab does).

Frame (site, `facilities`): floor at Y=0, cube centred on X and Z, lock and its hatch toward +X. Metres.
"""
import json

from cadkit import library
from cadkit.library import entry, note, out_dir, res, scene_path, write_entry
from cadkit.solids import expect, read_glb
from cadkit.tscn import Scene, Xform, rot_y

SLUG, GROUP = "dry_cube", "facilities"
USES: list[str] = ["docking_collar", "capsule_wall_hatch", "cable_gland"]

SHELL_SCENE = "res://assets/models/facilities/dry_cube/shell/access_cube.tscn"
SHELL_GLB = library.REPO / "assets" / "models" / "facilities" / SLUG / "shell" / "access_cube.glb"
SHELL_SOCKETS = SHELL_GLB.with_name("access_cube.sockets.json")
# the program's sizes, metres
CUBE_X, CUBE_Z, CUBE_H = 4.0, 3.0, 3.0
LOCK_X = 1.5
FIT = 0.1                                    # how far the baked shell's bounds may differ from the program's
FLOOR_TOP = 0.35                             # the first cube's floor deck; the interior anchors stand on it
SEAL_UP = 0.345                              # the docking collar's seal face above its mount (its component.yaml)
DIVER_CLEAR = (1.0, 2.0)                      # the clear opening a suited diver needs, metres (width, height)
HX = CUBE_X / 2
GLAND_Z = 1.44                               # the kick course on the long walls: a gland's brim seats on it


def sockets() -> dict[str, dict]:
    return {s["name"]: s for s in json.loads(SHELL_SOCKETS.read_text())}


def anchors_m() -> dict[str, tuple[float, float, float]]:
    top = FLOOR_TOP
    dock = sockets()["dock"]["at"]
    lock = sockets()["diver_lock"]["at"]
    return {
        "chamber": (0.0, CUBE_H / 2, 0.0),
        "diver_lock": (lock[0], lock[1], lock[2]),              # the lock's hatch, at its centre
        "console": (-0.7, top + 1.1, -1.0),
        "breakers": (-1.5, top + 1.0, 0.0),
        "data_coil": (0.5, top + 1.0, 1.0),
        "locker": (-0.8, top + 1.0, 1.1),
        "dock_saddle": (dock[0], dock[1] + SEAL_UP, dock[2]),    # the collar's seal face, where the sub comes to rest
        "roof_hatch": (dock[0], dock[1], dock[2]),               # the shaft's mouth under the collar
        "connector": (dock[0], dock[1] + SEAL_UP, dock[2]),
    }


def cameras() -> list[dict]:
    return [
        {"name": "outside_three_quarter", "pos": [-8.0, 4.5, -9.0], "look_at": [1.0, 1.3, 0.0], "fov": 40.0, "light": "sea", "reach": 40},
        {"name": "outside_roof", "pos": [-5.0, 6.0, -5.5], "look_at": [0.0, 3.2, 0.0], "fov": 40.0, "light": "sea", "reach": 40},
        {"name": "outside_lock", "pos": [9.0, 1.8, -3.5], "look_at": [3.0, 1.3, 0.0], "fov": 45.0, "light": "sea", "reach": 40},
        {"name": "outside_back", "pos": [-5.0, 3.0, 8.0], "look_at": [0.0, 1.3, 0.0], "fov": 45.0, "light": "sea", "reach": 40},
    ]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    collar, hatch = entry("docking_collar"), entry("capsule_wall_hatch")
    built = read_glb(SHELL_GLB)
    lo, hi = built["bounds"]                                      # metres
    want_lo, want_hi = (-HX, 0.0, -CUBE_Z / 2), (HX + LOCK_X, CUBE_H, CUBE_Z / 2)
    for ax, name in enumerate("xyz"):
        expect(abs(lo[ax] - want_lo[ax]) <= FIT and abs(hi[ax] - want_hi[ax]) <= FIT,
               f"the baked shell spans {lo[ax]:.2f}..{hi[ax]:.2f} m in {name}; the program's cube and lock span "
               f"{want_lo[ax]:.2f}..{want_hi[ax]:.2f}: rebuild it (tools/kiln_kit) or change the program")
    socks = sockets()
    dock, lock = socks["dock"], socks["diver_lock"]
    expect(dock["normal"] == [0, 1, 0] and abs(dock["at"][1] - CUBE_H) <= 0.01, "the dock socket is on the roof, facing up")
    expect(abs(dock["at"][1] + SEAL_UP - 3.35) <= 0.05, "the collar's seal face is at the program's saddle top (3.35 m, 3.85 on the plinth)")
    expect(dock["size"][0] >= collar["footprint_mm"][0] / 1000 - 1e-6, "the roof seat is narrower than the docking collar's flange")
    expect(lock["normal"] == [1, 0, 0] and abs(lock["at"][0] - (HX + LOCK_X)) <= 0.01, "the lock socket is on the lock's +X wall")
    clear = [c / 1000 for c in hatch["clear_opening_mm"]]
    scale = max(DIVER_CLEAR[0] / clear[0], DIVER_CLEAR[1] / clear[1])
    expect(lock["size"] == [round(c * scale, 3) for c in clear], f"the lock socket is {lock['size']} m; the hatch scaled by {scale:.3f} opens {clear[0] * scale:.2f} x {clear[1] * scale:.2f} m")
    swing = hatch["depth_mm"]["behind_origin"] / 1000 * scale
    expect(swing <= 1.15, f"the scaled hatch's leaf swings {swing:.2f} m into the lock; its pocket is 1.15 m deep")
    triangles = sum(built["surfaces"].values()) + collar["triangles"] + hatch["triangles"]
    expect(triangles <= 60000, f"{triangles} triangles; the facilities budget is 60000")
    s = Scene("DryCube")
    s.node("Exterior", instance=SHELL_SCENE)
    # the collar's frame: mount face on Z=0, mating face toward +Z; here +Z is up
    s.node("DockingCollar", instance=scene_path("docking_collar"),
           props={"transform": Xform.frame((1, 0, 0), (0, 0, -1), (0, 1, 0), tuple(dock["at"]))})
    # the hatch's frame: wall face on Z=0, the operator toward +Z; here +Z is +X, out of the lock
    s.node("LockHatch", instance=hatch["variants"]["left"],
           props={"transform": Xform.frame((0, 0, -scale), (0, scale, 0), (scale, 0, 0), tuple(lock["at"]))})
    # A field cable gland on each long side, at the foot of the wall between the middle ribs: always there, for
    # whichever site stands beside the cube to lay a cable to (SiteCables; a site may use either, both or neither).
    gland = entry("cable_gland")["sizes"]["field"]
    s.node("Gland_south", instance=gland["scene"], props={"transform": Xform(rot_y(180.0), (0.0, 0.0, -GLAND_Z))})
    s.node("Gland_north", instance=gland["scene"], props={"transform": Xform(rot_y(0.0), (0.0, 0.0, GLAND_Z))})
    triangles += 2 * gland["triangles"]
    expect(triangles <= 60000, f"{triangles} triangles with the glands; the facilities budget is 60000")
    for name, pos in anchors_m().items():
        s.node(name, type_="Marker3D", props={"transform": Xform(origin=pos)})
    s.write(d / f"{SLUG}.tscn")
    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cameras(), indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
    write_entry(GROUP, SLUG, {
        "kind": "facility",
        "summary": "Access cube: a baked ribbed concrete shell (kiln-modelled), 4 x 3 x 3 m, with a diver's lock (1.5 x 2 x 2.5 m) on +X "
                   "closed by a capsule_wall_hatch scaled to a suited diver (1.0 x 2.0 m clear), a field cable_gland at the foot of each long wall (Gland_south, Gland_north: a site lays its cable to either), and a docking_collar facing up on the roof (seal face 3.345 m up) where the sub "
                   "docks. Solid: no interior yet; its anchors mark where the console, breakers, data coil reader and locker "
                   "will stand. Static apart from the hatch.",
        "tags": ["facility", "access cube", "docking collar", "roof hatch", "dry cube", "chamber", "diver lock", "maintenance", "drone bay", "automated lab"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": None},
        "anchors": sorted(anchors_m()),
        "footprint_mm": [(CUBE_X + LOCK_X) * 1000, CUBE_Z * 1000],
        "mount": "floor at Y=0, cube centred on X and Z, lock and its hatch toward +X",
        "triangles": triangles,
    })
    return {"slug": SLUG, "triangles": triangles}
