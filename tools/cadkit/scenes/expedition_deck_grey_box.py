"""expedition_deck_grey_box: the expedition ship's operational deck as plain blocks (M38.1, #2476; concept #2467, look #2453),
built from `assets/models/vehicles/expedition_deck_grey_box/program.yaml`.

The hall (floor, side walls, bow and stern walls, sloped roof panels with skylight openings either side of the gantry and
none over it), the moon pool sunk at the bow end with its shaft walls and the iris door closing it (four triangular leaves,
flush with the deck), the overhead gantry (two rails hung from the roof, a trolley, the hook block) and the module arm.
Plain blocks; palette roles are for legibility only. No behaviour.

Frame (the sub grey boxes'): bow toward -Z, +X starboard, Y up; origin on the hall floor, on the centreline, at the middle of
the hall's length. Built in millimetres; the scene is in metres. The moon pool's size is one program parameter,
`moon_pool.moon_pool_size_m`. Every constraint is an `expect`: the workhorse and the scout fit the pool, the gantry lifts
each over the closed pool, the arm reaches each one's mount points, the skylights stand clear of the gantry.
"""
import json
import math

import build123d as bd
import yaml

from cadkit.library import note, out_dir, res, write_entry, REPO
from cadkit.solids import Solid, bbox_mm, expect, export_solids_glb
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "expedition_deck_grey_box", "vehicles"
USES: list[str] = []
PROGRAM = REPO / "assets" / "models" / "vehicles" / SLUG / "program.yaml"
TRIANGLE_BUDGET = 10_000_000        # Tristan's ruling (#2467): no effective triangle limit on this scene
FIT_MARGIN_M = 0.2                  # least gap between a vehicle's hull and the pool's edge
PLAYER_RADIUS_M = 0.3               # docs/crew_skeleton.md: the capsule


def mm(v: float) -> float:
    return v * 1000.0


def load() -> dict:
    return yaml.safe_load(PROGRAM.read_text())


def bx(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float) -> bd.Shape:
    """A box from metre bounds, as a solid in mm."""
    b = bd.Box(mm(x1 - x0), mm(y1 - y0), mm(z1 - z0), align=(bd.Align.MIN,) * 3)
    return b.moved(bd.Location((mm(x0), mm(y0), mm(z0))))


def vol(a: bd.Shape, b: bd.Shape) -> float:
    try:
        return float((a & b).volume)
    except Exception:
        return 0.0


def prism_z(pts: list[tuple[float, float]], z0: float, z1: float) -> bd.Shape:
    """A polygon given as (x, y) metres in the XY plane, extruded along +Z from z0 to z1 (metres)."""
    with bd.BuildPart() as p:
        with bd.BuildSketch(bd.Plane.XY.offset(mm(z0))):
            with bd.BuildLine():
                bd.Polyline(*[(mm(x), mm(y)) for x, y in pts], close=True)
            bd.make_face()
        bd.extrude(amount=mm(z1 - z0))
    return p.part


def prism_y(pts: list[tuple[float, float]], y0: float, y1: float) -> bd.Shape:
    """A polygon given as (x, z) metres in plan, extruded up from y0 to y1 (metres)."""
    with bd.BuildPart() as p:
        with bd.BuildSketch(bd.Plane.XZ.offset(-mm(y0))):       # XZ faces -Y; offset runs along its normal; local y is +Z
            with bd.BuildLine():
                bd.Polyline(*[(mm(x), mm(z)) for x, z in pts], close=True)
            bd.make_face()
        bd.extrude(amount=-mm(y1 - y0))
    return p.part


def vehicle_dims(spec: dict) -> dict:
    """(length along z, width across x, height) of a vehicle, from its own program file."""
    d = yaml.safe_load((REPO / spec["program"]).read_text())
    if "hull" in d:                                              # the workhorse
        h = d["hull"]
        return {"length": h["length_m"], "width": h["width_m"], "height": h["height_m"]}
    e = d["envelope"]
    if "wingspan_m" in e:                                        # the heavy
        return {"length": e["length_m"], "width": e["wingspan_m"], "height": e["height_m"]}
    return {"length": e["length_m"], "width": e["width_m"], "height": e["belly_height_m"]}     # the scout


def derived(p: dict) -> dict:
    h, mp, g = p["hall"], p["moon_pool"], p["gantry"]
    pw, pl = mp["moon_pool_size_m"]
    z0 = -h["length_m"] / 2 + mp["bow_gap_m"]
    pool = (-pw / 2, pw / 2, z0, z0 + pl)
    return {"pool": pool, "pool_c": (0.0, (pool[2] + pool[3]) / 2),
            "slope": (h["ridge_height_m"] - h["wall_height_m"]) / (h["width_m"] / 2),
            "arm_pivot": (0.0, g["rail_underside_y_m"] - g["arm_mount_drop_m"], (pool[2] + pool[3]) / 2 + g["arm_mount_dz_m"])}


def roof_y(p: dict, x: float) -> float:
    """The roof's inner surface at x (metres)."""
    h = p["hall"]
    return h["wall_height_m"] + (h["ridge_height_m"] - h["wall_height_m"]) * (1 - abs(x) / (h["width_m"] / 2))


def hall_shell(p: dict, d: dict) -> bd.Shape:
    """Walls, bow and stern walls and roof panels as one solid, with the skylight openings cut."""
    h = p["hall"]
    hw, L, t, rt = h["width_m"] / 2, h["length_m"], h["wall_m"], h["roof_m"]
    wh, rh, s = h["wall_height_m"], h["ridge_height_m"], d["slope"]
    inner = [(-hw, 0.0), (hw, 0.0), (hw, wh), (0.0, rh), (-hw, wh)]
    out_wall_top = wh - s * t + rt                                # the outer roof line, parallel and rt above the inner
    outer = [(-hw - t, 0.0), (hw + t, 0.0), (hw + t, out_wall_top), (0.0, rh + rt), (-hw - t, out_wall_top)]
    shell = prism_z(outer, -L / 2 - t, L / 2 + t) - prism_z(inner, -L / 2, L / 2)
    sk = p["skylights"]
    for side in (-1, 1):
        xa, xb = sorted((side * sk["x_from_m"], side * sk["x_to_m"]))
        for za, zb in sk["z_spans_m"]:
            shell = shell - bx(xa, xb, wh - 1.0, rh + 2.0, za, zb)
    return shell


def floor_and_pool(p: dict, d: dict) -> tuple[bd.Shape, bd.Shape]:
    """(the floor slab with the pool cut and the shaft walls under it, the iris leaves)."""
    h, mp = p["hall"], p["moon_pool"]
    hw, L, fl = h["width_m"] / 2, h["length_m"], h["floor_m"]
    x0, x1, z0, z1 = d["pool"]
    sw, depth = mp["shaft_wall_m"], mp["depth_m"]
    slab = bx(-hw - h["wall_m"], hw + h["wall_m"], -fl, 0.0, -L / 2 - h["wall_m"], L / 2 + h["wall_m"])
    shaft = bx(x0 - sw, x1 + sw, -depth, 0.0, z0 - sw, z1 + sw)
    body = (slab + shaft) - bx(x0, x1, -depth - 1.0, 1.0, z0, z1)
    return body, iris(p, d)


def iris(p: dict, d: dict) -> bd.Shape:
    """The closed iris: `iris_leaves` triangular leaves fanned from the pool's centre, flush with the deck."""
    mp = p["moon_pool"]
    x0, x1, z0, z1 = d["pool"]
    cx, cz = d["pool_c"]
    g, n = mp["iris_gap_m"] / 2, mp["iris_leaves"]
    corners = [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
    leaves = None
    for i in range(n):
        a, b = corners[i % 4], corners[(i + 1) % 4]
        c = (cx, cz)
        # shrink each triangle toward its own centroid by the half gap, so the leaves do not touch
        tri = [a, b, c]
        gx, gz = sum(v[0] for v in tri) / 3, sum(v[1] for v in tri) / 3
        shrunk = []
        for vx, vz in tri:
            dx, dz = gx - vx, gz - vz
            n_ = math.hypot(dx, dz)
            shrunk.append((vx + dx / n_ * g * 2.5, vz + dz / n_ * g * 2.5))
        leaf = prism_y(shrunk, -mp["iris_thickness_m"], 0.0)
        leaves = leaf if leaves is None else leaves + leaf
    return leaves


def gantry(p: dict, d: dict) -> tuple[bd.Shape, bd.Shape, dict]:
    """(rails, hangers and trolley, the hook block, the arm's parts) as solids."""
    g = p["gantry"]
    ru, rd, rw = g["rail_underside_y_m"], g["rail_depth_m"], g["rail_width_m"]
    cz = d["pool_c"][1]
    rails, struts = None, None
    for sx in (-1, 1):
        x = sx * g["rail_x_m"]
        r = bx(x - rw / 2, x + rw / 2, ru, ru + rd, g["rail_from_z_m"], g["rail_to_z_m"])
        rails = r if rails is None else rails + r
        z = g["rail_from_z_m"]
        while z <= g["rail_to_z_m"] + 1e-6:
            top = roof_y(p, x) + 0.05                              # reach into the roof panel: hung from it
            st = bx(x - rw / 2, x + rw / 2, ru + rd, top, z - 0.15, z + 0.15)
            struts = st if struts is None else struts + st
            z += g["hanger_pitch_m"]
    tl, td = g["trolley_length_m"], g["trolley_depth_m"]
    trolley = bx(-g["rail_x_m"] - rw / 2, g["rail_x_m"] + rw / 2, ru - td, ru, cz - tl / 2, cz + tl / 2)
    hs = g["hook_size_m"]
    hook_bottom = ru - g["hook_stack_m"]
    hook = bx(-hs / 2, hs / 2, hook_bottom, ru - td, cz - hs / 2, cz + hs / 2)
    px, py, pz = d["arm_pivot"]
    aw = g["arm_width_m"]
    boom_len = g["arm_reach_m"] * 0.4
    base = bx(px - aw, px + aw, py - aw, ru - td, pz - aw, pz + aw)
    boom = bx(px - aw / 2, px + aw / 2, py - aw / 2, py + aw / 2, pz, pz + boom_len)
    fore = bx(px - aw / 2, px + aw / 2, py - g["arm_drop_m"], py + aw / 2, pz + boom_len - aw, pz + boom_len)
    return rails + struts, trolley, hook, {"base": base, "boom": boom, "fore": fore, "boom_end_z": pz + boom_len}


def mount_world(p: dict, d: dict, spec: dict) -> list[tuple[float, float, float]]:
    """A vehicle's mount points hung over the pool's centre, its keel hang_height above the deck."""
    cx, cz = d["pool_c"]
    hang = p["gantry"]["hang_height_m"]
    return [(cx + x, hang + y, cz + z) for x, y, z in spec["mount_points_m"]]


def check(p: dict, d: dict, shell: bd.Shape, floor: bd.Shape, leaves: bd.Shape, rails: bd.Shape) -> dict:
    h, mp, g, sk = p["hall"], p["moon_pool"], p["gantry"], p["skylights"]
    x0, x1, z0, z1 = d["pool"]
    pw, pl = x1 - x0, z1 - z0
    hw, L = h["width_m"] / 2, h["length_m"]
    report: dict = {"pool_m": [pw, pl]}
    # the pool: inside the hall with walkways round it
    expect(x0 - mp["shaft_wall_m"] >= -hw and x1 + mp["shaft_wall_m"] <= hw, "the pool and its shaft walls are wider than the hall")
    for what, gap in (("port", x0 + hw), ("starboard", hw - x1), ("bow", z0 + L / 2)):
        expect(gap >= p["walkway_min_m"], f"the {what} walkway round the pool is {gap:.2f} m, under {p['walkway_min_m']} m")
    expect(p["walkway_min_m"] >= 2 * PLAYER_RADIUS_M, "the walkway minimum is narrower than the player capsule")
    expect(z1 < L / 2 - 6.0, "the pool leaves under 6 m of deck at the stern end")
    # vehicles
    ru, hook_stack, margin, hang = g["rail_underside_y_m"], g["hook_stack_m"], g["lift_margin_m"], g["hang_height_m"]
    pivot = d["arm_pivot"]
    for name, spec in p["vehicles"].items():
        v = vehicle_dims(spec)
        fits = v["width"] + 2 * FIT_MARGIN_M <= pw and v["length"] + 2 * FIT_MARGIN_M <= pl
        report[name] = {"size_m": [v["width"], v["length"], v["height"]], "side_gap_m": (pw - v["width"]) / 2, "end_gap_m": (pl - v["length"]) / 2,
                        "lift_clear_m": (ru - hook_stack) - (hang + v["height"])}
        if spec["must_fit"]:
            expect(fits, f"the {name} ({v['length']} x {v['width']} m) does not fit the pool {pl} x {pw} m with {FIT_MARGIN_M} m to spare")
            expect((ru - hook_stack) - (hang + v["height"]) >= margin,
                   f"gantry lift over the closed pool: the {name} ({v['height']} m high, hung {hang} m up) leaves "
                   f"{(ru - hook_stack) - (hang + v['height']):.2f} m under the hook; {margin} m is wanted")
        for i, (mx, my, mz) in enumerate(mount_world(p, d, spec)):
            dist = math.dist(pivot, (mx, my, mz))
            report[name].setdefault("arm_dist_m", []).append(round(dist, 2))
            if spec["must_fit"]:
                expect(dist <= g["arm_reach_m"], f"the arm cannot reach the {name}'s mount point {i}: {dist:.2f} m, reach {g['arm_reach_m']} m")
    # skylights: openings through the roof, none over the gantry
    gx = g["rail_x_m"] + g["rail_width_m"] / 2
    expect(sk["x_from_m"] - gx >= sk["gantry_margin_m"], f"a skylight is {sk['x_from_m'] - gx:.2f} m from the gantry; {sk['gantry_margin_m']} m is wanted")
    for side in (-1, 1):
        for za, zb in sk["z_spans_m"]:
            xa, xb = sorted((side * sk["x_from_m"], side * sk["x_to_m"]))
            mid_x, mid_z = (xa + xb) / 2, (za + zb) / 2
            probe = bx(mid_x - 0.2, mid_x + 0.2, roof_y(p, mid_x) - 0.1, roof_y(p, mid_x) + h["roof_m"] + 0.1, mid_z - 0.2, mid_z + 0.2)
            expect(vol(probe, shell) < 1.0, f"a skylight at x {mid_x:.1f}, z {mid_z:.1f} is not open through the roof")
    over = bx(-gx, gx, roof_y(p, 0) - 0.2, h["ridge_height_m"] + 1, -L / 2, L / 2)
    expect(vol(over, shell) > 1.0, "the roof over the gantry is missing")
    for sx in (-1, 1):                                             # the roof solid over each rail is intact
        for z in (z0 + 1, d["pool_c"][1], g["rail_to_z_m"] - 1):
            probe = bx(sx * g["rail_x_m"] - 0.1, sx * g["rail_x_m"] + 0.1, roof_y(p, g["rail_x_m"]) + 0.02, roof_y(p, g["rail_x_m"]) + 0.2, z - 0.1, z + 0.1)
            expect(vol(probe, shell) > 1.0, "a skylight opens over the gantry")
    # the gantry: over the pool, under the roof, and the iris closes the pool
    expect(g["rail_from_z_m"] <= z0 and g["rail_to_z_m"] >= z1, "the rails do not span the whole pool")
    expect(ru + g["rail_depth_m"] < roof_y(p, g["rail_x_m"]), "the rails do not fit under the roof")
    lo, hi = bbox_mm(leaves)
    expect(abs((hi[0] - lo[0]) - mm(pw)) < 150 and abs((hi[2] - lo[2]) - mm(pl)) < 150, "the iris does not cover the pool")
    expect(abs(hi[1]) < 1.0, "the closed iris is not flush with the deck")
    expect(vol(leaves, floor) < 1.0, "the iris leaves overlap the floor")
    hl, hh = bbox_mm(shell)
    expect(abs((hh[0] - hl[0]) - mm(h["width_m"] + 2 * h["wall_m"])) < 1.0, "the hall's width is not the program's")
    return report


def anchors(p: dict, d: dict) -> dict[str, tuple[float, float, float]]:
    x0, x1, z0, z1 = d["pool"]
    cx, cz = d["pool_c"]
    g = p["gantry"]
    out = {"pool": (cx, 0.0, cz), "iris": (cx, 0.0, cz),
           "gantry_rail_start": (0.0, g["rail_underside_y_m"], g["rail_from_z_m"]),
           "gantry_rail_end": (0.0, g["rail_underside_y_m"], g["rail_to_z_m"]),
           "arm_mount": d["arm_pivot"]}
    for name, spec in p["vehicles"].items():
        for i, pt in enumerate(mount_world(p, d, spec)):
            out[f"arm_target_{name}_{i}"] = pt
    return out


def cameras(p: dict, d: dict) -> list[dict]:
    cz = d["pool_c"][1]
    return [
        {"name": "hall_from_stern", "pos": [5.0, 3.0, 17.0], "look_at": [0.0, 2.0, cz], "fov": 70.0, "light": "white", "reach": 60},
        {"name": "eye_level_pool_edge", "pos": [7.5, 1.7, cz + 9.0], "look_at": [0.0, 1.5, cz - 2.0], "fov": 75.0, "light": "white", "reach": 60},
        {"name": "gantry_close", "pos": [3.5, 5.0, cz + 8.0], "look_at": [0.0, 8.0, cz], "fov": 60.0, "light": "white", "reach": 60},
        {"name": "top", "pos": [0.0, 40.0, 0.5], "look_at": [0.0, 0.0, 0.0], "fov": 45.0, "light": "white", "reach": 80},
    ]


def build() -> dict:
    p = load()
    d = derived(p)
    shell = hall_shell(p, d)
    floor, leaves = floor_and_pool(p, d)
    rails, trolley, hook, arm = gantry(p, d)
    report = check(p, d, shell, floor, leaves, rails)
    out = out_dir(GROUP, SLUG)
    hall = export_solids_glb([Solid(shell, "interior_panel"), Solid(floor, "deck")], out / f"{SLUG}.glb", "ExpeditionDeckGreyBox")
    fit = export_solids_glb([Solid(leaves, "hull_metal"), Solid(rails, "interior_dark"), Solid(trolley, "trim_black"), Solid(hook, "control_interface"),
                             Solid(arm["base"] + arm["boom"] + arm["fore"], "control_interface")], out / f"{SLUG}_fittings.glb", "Fittings")
    s = Scene("ExpeditionDeckGreyBox")
    s.node("Hall", instance=hall["glb"])
    s.node("Fittings", instance=fit["glb"])
    for name, pos in anchors(p, d).items():
        s.node(name, type_="Marker3D", props={"transform": Xform(origin=pos)})
    s.write(out / f"{SLUG}.tscn")
    review = out / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cameras(p, d), indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
    tris = hall["triangles"] + fit["triangles"]
    h = p["hall"]
    write_entry(GROUP, SLUG, {
        "kind": "hull",
        "summary": "Expedition ship operational deck grey box: a 22 x 38 m hall with a sloped roof (skylight openings either side of the gantry, none over it), "
                   "the moon pool sunk at the bow end (one size parameter) closed by a four-leaf iris, and the overhead gantry rail with its trolley, hook "
                   "and module arm. Plain blocks; anchors for the pool, the iris, the rail ends, the arm mount and the arm's target points on each vehicle.",
        "tags": ["expedition ship", "deck", "hall", "moon pool", "iris", "gantry", "arm", "skylight", "grey box"],
        "uses": USES,
        "scene": res(out / f"{SLUG}.tscn"),
        "behaviour": {"script": None},
        "anchors": sorted(anchors(p, d)),
        "program": f"assets/models/vehicles/{SLUG}/program.yaml",
        "mount": "hall frame: bow toward -Z, +X starboard, Y up; origin on the floor at the hall's centre; metres",
        "size_m": [h["width_m"] + 2 * h["wall_m"], h["ridge_height_m"] + h["roof_m"], h["length_m"] + 2 * h["wall_m"]],
        "triangles": tris,
        "triangle_budget": TRIANGLE_BUDGET,
        "fit_report": report,
    })
    return {"slug": SLUG, "triangles": tris, "report": report}
