"""dry_cube: the shared access cube (concept #1052, draft #1007; built to the drone bay's `chamber` and `lock`).

The scene keeps the name `dry_cube` so the sites that instance it do not churn. On its roof is the docking saddle of
`access_cube/program.yaml` (3.2 x 2.4 x 0.35 m) with a connector ring and a round roof hatch at its centre, opening
into the cube; a ladder runs from the hatch down to the floor deck. The program's heights include its 0.5 m plinth,
which the sites add, so the saddle's top is 3.35 m above this scene's floor (3.85 m in the program).

A ribbed concrete cube about 4 x 3 x 3 m for one or two crew, with a diver's lock 1.5 x 2 x 2.5 m on its +X side
(flood, enter, drain). Exterior and interior are separate GLBs. The interior holds a console, a breaker panel, a data
coil reader and a spares locker, all static solids. No script and no behaviour: the anchors (Marker3D) are where the
parent binds the objectives. Frame (site, `facilities`): floor at Y=0, cube centred on X and Z, lock and its outer
door toward +X. Dimensions in millimetres; the scene is in metres.
"""
import json

import build123d as bd

from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb
from cadkit.facility_checks import expect_grounded, expect_interior_inside, expect_opening
from cadkit.library import note, out_dir, res, write_entry
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "dry_cube", "facilities"
USES: list[str] = []

# cube: the drone bay's `chamber` box is 4 (X) x 3 (Z), 3 m high
CUBE_X, CUBE_Z, CUBE_H = 4000.0, 3000.0, 3000.0
RIB_T, RIB_W = 100.0, 200.0                 # ribs stand this far proud of the body and are this wide
FLOOR_T, ROOF_T = 320.0, 100.0               # body floor slab, and roof body (ribs add to it on top)
WALL_T = 200.0                               # body wall; ribs make it 300 where they stand
DECK_Y, DECK_T = 300.0, 50.0                 # the interior's floor deck; it bites into the slab, top at 350
# lock: the program's `lock` box is 1.5 (X) x 2 (Z), 2.5 m high, outside the cube's +X face
LOCK_X, LOCK_Z, LOCK_H = 1500.0, 2000.0, 2500.0
LOCK_FLOOR_T, LOCK_ROOF_T, LOCK_WALL_T = 200.0, 100.0, 200.0
LOCK_OUTER_T, FRAME_T = 150.0, 50.0          # the outer door's wall, and the frame standing proud of it
# openings (a suited diver is 1.0 m wide, 2.0 m high; cut with margin for the probe)
DOOR_W, DOOR_H = 1100.0, 2060.0
FRAME_W = 150.0

# docking saddle on the roof (program `dock_saddle`: 3.2 x 2.4 x 0.35 m, centred on the cube) and its round roof hatch
SADDLE_X, SADDLE_Z, SADDLE_H = 3200.0, 2400.0, 350.0
SADDLE_TOP = CUBE_H + SADDLE_H               # 3350 here; the program's 3850 includes the 500 mm plinth
RING_H = 50.0                                # the connector ring stands this far above the saddle slab
RING_R_IN, RING_R_OUT = 500.0, 640.0
HATCH_R = 500.0                              # clear opening 1.0 m across: a suited diver is 0.9 m
SUB_X, SUB_Z = 10000.0, 3800.0               # the sub's footprint on the saddle

HX, HZ = CUBE_X / 2, CUBE_Z / 2


def bx(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float) -> bd.Shape:
    b = bd.Box(x1 - x0, y1 - y0, z1 - z0, align=(bd.Align.MIN, bd.Align.MIN, bd.Align.MIN))
    return b.moved(bd.Location((x0, y0, z0)))


def cube_shell() -> tuple[bd.Shape, bd.Shape]:
    """(the cube's walls with ribs, its cavity). The +X wall is the lock's, with the inner door cut."""
    body = bx(-HX + RIB_T, HX, 0, CUBE_H - RIB_T, -HZ + RIB_T, HZ - RIB_T)
    cavity = bx(-HX + RIB_T + WALL_T, HX - 300, FLOOR_T, CUBE_H - RIB_T - ROOF_T, -HZ + RIB_T + WALL_T, HZ - RIB_T - WALL_T)
    ribs = []
    for x in (-1500.0, -500.0, 500.0, 1500.0):                    # vertical ribs on the two long faces, and ribs over the roof
        for s in (-1, 1):
            z0, z1 = (HZ - RIB_T, HZ) if s > 0 else (-HZ, -HZ + RIB_T)
            ribs.append(bx(x - RIB_W / 2, x + RIB_W / 2, 0, CUBE_H - RIB_T, z0, z1))
        ribs.append(bx(x - RIB_W / 2, x + RIB_W / 2, CUBE_H - RIB_T, CUBE_H, -HZ + RIB_T, HZ - RIB_T))
    for z in (-900.0, 0.0, 900.0):                                # and on the -X face
        ribs.append(bx(-HX, -HX + RIB_T, 0, CUBE_H - RIB_T, z - RIB_W / 2, z + RIB_W / 2))
    shell = body
    for r in ribs:
        shell = shell + r
    shell = shell - cavity
    door = bx(HX - 300 - 10, HX + 10, FLOOR_T, FLOOR_T + DOOR_H, -DOOR_W / 2, DOOR_W / 2)       # inner door, through the +X wall
    return shell - door, cavity


def lock_shell() -> tuple[bd.Shape, bd.Shape, bd.Shape]:
    """(the lock's concrete body, its door frame, its cavity). Outer door toward +X."""
    x0, x1 = HX, HX + LOCK_X
    body_top = LOCK_H - 100.0
    body = bx(x0, x1 - FRAME_T, 0, body_top, -LOCK_Z / 2, LOCK_Z / 2)
    for x in (x0 + 400.0, x0 + 900.0):                            # roof ribs
        body = body + bx(x - RIB_W / 2, x + RIB_W / 2, body_top, LOCK_H, -LOCK_Z / 2, LOCK_Z / 2)
    cavity = bx(x0 - 10, x1 - FRAME_T - LOCK_OUTER_T, LOCK_FLOOR_T, body_top - LOCK_ROOF_T, -LOCK_Z / 2 + LOCK_WALL_T, LOCK_Z / 2 - LOCK_WALL_T)
    door = bx(x1 - FRAME_T - LOCK_OUTER_T - 10, x1 + 10, LOCK_FLOOR_T, LOCK_FLOOR_T + DOOR_H, -DOOR_W / 2, DOOR_W / 2)
    frame = bx(x1 - FRAME_T, x1, LOCK_FLOOR_T - 50, LOCK_FLOOR_T + DOOR_H + FRAME_W, -DOOR_W / 2 - FRAME_W, DOOR_W / 2 + FRAME_W) - door
    return body - cavity - door, frame, cavity


def cyl(r: float, y0: float, y1: float) -> bd.Shape:
    c = bd.Cylinder(r, y1 - y0, align=(bd.Align.CENTER, bd.Align.CENTER, bd.Align.MIN)).rotate(bd.Axis.X, -90)
    return c.moved(bd.Location((0, y0, 0)))


def saddle() -> bd.Shape:
    """The docking saddle: a slab on the roof ribs, a connector ring round the hatch, the hatch cut through."""
    slab = bx(-SADDLE_X / 2, SADDLE_X / 2, CUBE_H - 10, SADDLE_TOP - RING_H, -SADDLE_Z / 2, SADDLE_Z / 2)
    ring = cyl(RING_R_OUT, SADDLE_TOP - RING_H - 1, SADDLE_TOP) - cyl(RING_R_IN, SADDLE_TOP - RING_H - 2, SADDLE_TOP + 1)
    return (slab + ring) - cyl(HATCH_R, CUBE_H - 20, SADDLE_TOP + 1)


def exterior() -> tuple[list[Solid], bd.Shape, bd.Shape]:
    cube, cube_cavity = cube_shell()
    cube = cube - cyl(HATCH_R, CUBE_H - RIB_T - ROOF_T - 10, CUBE_H + 10)       # the roof hatch, through ribs and roof
    dock = saddle()
    lock, frame, lock_cavity = lock_shell()
    walls = cube + lock
    # the cube: 4 x 3 x 3 m
    (clo, chi), _ = bbox_mm(cube), None
    expect(abs((chi[0] - clo[0]) - CUBE_X) <= 100 and abs((chi[2] - clo[2]) - CUBE_Z) <= 100 and abs((chi[1] - clo[1]) - CUBE_H) <= 100,
           f"cube is {chi[0]-clo[0]:.0f} x {chi[2]-clo[2]:.0f} x {chi[1]-clo[1]:.0f} mm; the brief is 4000 x 3000 x 3000 (+-100)")
    expect(abs(clo[0] + HX) <= 1 and abs(clo[2] + HZ) <= 1 and abs(chi[2] - HZ) <= 1, "cube is centred on X and Z")
    # the lock: 1.5 x 2 x 2.5 m, outside the cube
    lock_all = lock + frame
    llo, lhi = bbox_mm(lock_all)
    expect(abs((lhi[0] - llo[0]) - LOCK_X) <= 50 and abs((lhi[2] - llo[2]) - LOCK_Z) <= 50 and abs((lhi[1] - llo[1]) - LOCK_H) <= 50,
           f"lock is {lhi[0]-llo[0]:.0f} x {lhi[2]-llo[2]:.0f} x {lhi[1]-llo[1]:.0f} mm; the brief is 1500 x 2000 x 2500")
    expect(llo[0] >= HX - 1, "lock stands on the cube's +X side")
    expect_grounded(cube, "dry cube")
    expect_grounded(lock_all, "diver's lock")
    # the lock's outer door: clear for a suited diver (1.0 x 2.0 m), measured in the built wall; and the inner door
    expect_opening(lock_all, "lock outer door", (HX + LOCK_X - 25, LOCK_FLOOR_T + 100, 0), "z", 1000.0, 2000.0, sill_y=LOCK_FLOOR_T)
    expect_opening(cube, "lock inner door", (HX - 150, FLOOR_T + 100, 0), "z", 1000.0, 2000.0, sill_y=FLOOR_T)
    # headroom of the room, floor deck to roof underside
    _, chi_cav = bbox_mm(cube_cavity)
    headroom = chi_cav[1] - (DECK_Y + DECK_T)
    expect(headroom >= 2400, f"headroom {headroom:.0f} mm; a crew room needs 2400")
    expect(bbox_mm(lock_cavity)[1][1] - LOCK_FLOOR_T >= 2000, "lock cavity is at least 2.0 m high")
    # the saddle: top at the program's height, resting on the roof, with a hatch a suited diver fits
    slo, shi = bbox_mm(dock)
    expect(abs(shi[1] - SADDLE_TOP) <= 50, f"saddle top is {shi[1]:.0f} mm; the program's is {SADDLE_TOP:.0f} (3850 on its plinth)")
    expect(abs((shi[0] - slo[0]) - SADDLE_X) <= 50 and abs((shi[2] - slo[2]) - SADDLE_Z) <= 50, "saddle is 3.2 x 2.4 m")
    expect(slo[1] <= CUBE_H and (dock & cube).volume > 0, "the saddle is not supported by the roof")
    for along in ("x", "z"):
        expect_opening(dock + cube, f"roof hatch ({along})", (0, CUBE_H + 150, 0), along, 900.0, 0.0, sill_y=CUBE_H)
        expect_opening(cube, f"roof hatch through the roof ({along})", (0, CUBE_H - RIB_T - ROOF_T + 50, 0), along, 900.0, 0.0, sill_y=CUBE_H - RIB_T - ROOF_T)
    # nothing but the saddle rises above the roof inside the sub's 10 x 3.8 m footprint centred on the hatch
    _, whi = bbox_mm(walls + frame)
    expect(whi[1] <= CUBE_H + 1, f"the cube or lock rises to {whi[1]:.0f} mm, above the roof line {CUBE_H:.0f}, under the sub's footprint")
    expect(slo[0] >= -SUB_X / 2 and shi[0] <= SUB_X / 2 and slo[2] >= -SUB_Z / 2 and shi[2] <= SUB_Z / 2, "saddle lies inside the sub's footprint")
    solids = [Solid(walls, "concrete"), Solid(frame, "infra_metal"), Solid(dock, "infra_metal")]
    return solids, cube, walls + frame + dock


def interior() -> list[Solid]:
    lo_x, hi_x = -HX + RIB_T + WALL_T + 10, HX - 300 - 10        # inside the cavity, a hair clear of the walls
    lo_z, hi_z = -HZ + RIB_T + WALL_T + 10, HZ - RIB_T - WALL_T - 10
    top = DECK_Y + DECK_T
    deck = bx(lo_x, hi_x, DECK_Y, top, lo_z, hi_z)
    # console on the back (-Z) wall: a desk with a raked screen bank
    desk = bx(-1300, -100, top, top + 850, lo_z, lo_z + 600)
    screens = bx(-1250, -150, top + 850, top + 1350, lo_z, lo_z + 120)
    keys = bx(-1250, -150, top + 850, top + 900, lo_z + 120, lo_z + 560)
    # breaker panel on the -X wall: a steel cabinet with a strip of breaker modules
    breakers = bx(lo_x, lo_x + 220, top + 300, top + 1700, -500, 500)
    modules = bx(lo_x + 220, lo_x + 250, top + 700, top + 1400, -400, 400)
    # data coil reader on the +Z side: a pedestal with a reader head
    pedestal = bx(300, 700, top, top + 950, hi_z - 400, hi_z)
    head = bx(350, 650, top + 950, top + 1100, hi_z - 350, hi_z - 50)
    # spares locker on the +Z wall
    locker = bx(-1300, -300, top, top + 1900, hi_z - 450, hi_z)
    door_line = bx(-1300, -300, top + 100, top + 1800, hi_z - 470, hi_z - 450)
    # a ladder from the roof hatch to the floor deck: two rails and rungs, under the hatch
    rail_top = 2650.0                                              # the exterior's min wall below the roof ribs
    rails = [bx(x - 25, x + 25, top, rail_top, 300, 350) for x in (-250.0, 250.0)]
    rungs = [bx(-250, 250, y - 15, y + 15, 310, 340) for y in range(int(top) + 300, int(rail_top), 300)]
    ladder = rails + rungs
    clear = (DECK_Y + DECK_T)
    expect(CUBE_H - RIB_T - ROOF_T - clear >= 2400, "headroom under the roof hatch is at least 2.4 m")
    parts = {"console": [desk, screens, keys], "breakers": [breakers, modules], "coil": [pedestal, head], "locker": [locker, door_line]}
    for name, shapes in parts.items():
        for s in shapes:
            lo, hi = bbox_mm(s)
            # nothing stands in the diver's path from the +X door
            expect(not (hi[0] > 1000 and lo[2] < 700 and hi[2] > -700), f"{name} blocks the way in from the lock")
    return [Solid(deck, "interior_dark"), Solid(desk, "control_grey"), Solid(screens, "screen_off"), Solid(keys, "control_interface"),
            Solid(breakers, "control_grey"), Solid(modules, "indicator_ok"), Solid(pedestal, "control_grey"),
            Solid(head, "indicator_warn"), Solid(locker, "interior_panel"), Solid(door_line, "trim_black")] + [Solid(r, "infra_metal") for r in ladder]


def anchors_m() -> dict[str, tuple[float, float, float]]:
    top = (DECK_Y + DECK_T) / 1000
    return {
        "chamber": (0.0, CUBE_H / 2000, 0.0),
        "diver_lock": ((HX + LOCK_X) / 1000, 1.4, 0.0),           # the outer door, at a diver's working height
        "console": (-0.7, top + 1.1, -1.0),
        "breakers": (-1.5, top + 1.0, 0.0),
        "data_coil": (0.5, top + 1.0, 1.0),
        "locker": (-0.8, top + 1.0, 1.1),
        "dock_saddle": (0.0, SADDLE_TOP / 1000, 0.0),            # its top centre, where the sub's keel rests
        "roof_hatch": (0.0, (SADDLE_TOP - RING_H) / 1000, 0.0),  # the hatch, at the saddle slab's top
        "connector": (0.0, SADDLE_TOP / 1000, 0.0),             # the connector ring
    }


def cameras() -> list[dict]:
    return [
        {"name": "outside_three_quarter", "pos": [-8.0, 4.5, -9.0], "look_at": [1.0, 1.3, 0.0], "fov": 40.0, "light": "sea", "reach": 40},
        {"name": "outside_roof", "pos": [-5.0, 6.0, -5.5], "look_at": [0.0, 3.2, 0.0], "fov": 40.0, "light": "sea", "reach": 40},
        {"name": "inside_ladder", "pos": [-0.5, 1.6, -0.9], "look_at": [0.0, 2.2, 0.3], "fov": 80.0, "light": "white"},
        {"name": "outside_lock", "pos": [9.0, 1.8, -3.5], "look_at": [3.0, 1.3, 0.0], "fov": 45.0, "light": "sea", "reach": 40},
        {"name": "outside_back", "pos": [-5.0, 3.0, 8.0], "look_at": [0.0, 1.3, 0.0], "fov": 45.0, "light": "sea", "reach": 40},
        {"name": "inside_from_door", "pos": [1.6, 1.8, 0.0], "look_at": [-1.0, 1.1, 0.0], "fov": 80.0, "light": "white"},
        {"name": "inside_console", "pos": [1.2, 1.8, 0.9], "look_at": [-0.7, 1.0, -1.0], "fov": 75.0, "light": "white"},
        {"name": "inside_red", "pos": [1.2, 1.8, 0.9], "look_at": [-0.7, 1.0, -1.0], "fov": 75.0, "light": "red"},
    ]


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    ext_solids, cube, ext_shape = exterior()
    int_solids = interior()
    int_shape = int_solids[0].shape
    for s in int_solids[1:]:
        int_shape = int_shape + s.shape
    expect_interior_inside(int_shape, cube, "dry cube interior")
    ext = export_solids_glb(ext_solids, d / f"{SLUG}_exterior.glb", "DryCubeExterior")
    inn = export_solids_glb(int_solids, d / f"{SLUG}_interior.glb", "DryCubeInterior")
    triangles = ext["triangles"] + inn["triangles"]
    expect(triangles <= 60000, f"{triangles} triangles; the facilities budget is 60000")
    s = Scene("DryCube")
    s.node("Exterior", instance=ext["glb"])
    s.node("Interior", instance=inn["glb"])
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
        "summary": "Access cube: ribbed concrete, 4 x 3 x 3 m, with a diver's lock (1.5 x 2 x 2.5 m) on +X and a docking saddle "
                   "(3.2 x 2.4 x 0.35 m) on the roof with a connector ring and round roof hatch over a ladder; "
                   "interior has a console, breaker panel, data coil reader and spares locker. Static; anchors only.",
        "tags": ["facility", "access cube", "dock saddle", "roof hatch", "dry cube", "chamber", "diver lock", "maintenance", "drone bay", "automated lab"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": None},
        "anchors": sorted(anchors_m()),
        "footprint_mm": [CUBE_X + LOCK_X, CUBE_Z],
        "mount": "floor at Y=0, cube centred on X and Z, lock and its outer door toward +X",
        "triangles": triangles,
    })
    return {"slug": SLUG, "triangles": triangles}
