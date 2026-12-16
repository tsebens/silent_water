"""expedition_deck_grey_box: the expedition ship's operational deck as plain blocks (M38.1, #2476 and M38.2, #2477; concept #2467, look #2453),
built from `assets/models/vehicles/expedition_deck_grey_box/program.yaml`.

The hall (floor, side walls, bow and stern walls, sloped roof panels with skylight openings either side of the gantry and
none over it), the moon pool sunk at the bow end with its shaft walls and the iris door closing it (four triangular leaves,
flush with the deck), the overhead gantry (two rails hung from the roof, a trolley, the hook block) and the module arm.
Plain blocks; palette roles are for legibility only. No behaviour.

M38.2 adds the far end: three terraces climbing toward the stern (lower, mid, and the science lab over the lower one), three
stair runs, a placeholder block per station, the maintenance terminal facing the sub, the launch gathering point (an open
ring), and opening-only doorways cut through the walls. Each has an anchor. The checks: head clearance sampled over every
walkable surface, stairs connect every level, no level cut off, the maintenance terminal sees the arm and the hung sub.

Frame (the sub grey boxes'): bow toward -Z, +X starboard, Y up; origin on the hall floor, on the centreline, at the middle of
the hall's length. Built in millimetres; the scene is in metres. The moon pool's size is one program parameter,
`moon_pool.moon_pool_size_m`. Every constraint is an `expect`: the workhorse and the scout fit the pool, the gantry lifts
each over the closed pool, the arm reaches each one's mount points, the skylights stand clear of the gantry.
"""
import json
import math

import build123d as bd
import numpy as np
import yaml

from cadkit.library import note, out_dir, res, write_entry, REPO
from cadkit.handrail import build_handrail
from cadkit.solids import Solid, at, bbox_mm, expect, export_solids_glb
from cadkit.tscn import Raw, Scene, Xform

SLUG, GROUP = "expedition_deck_grey_box", "vehicles"
USES: list[str] = []
HANDRAIL_ROLES = {"top_rail": "handrail_top", "posts": "handrail_post", "intermediate_rails": "handrail_mid", "kick_plate": "handrail_kick"}
HANDRAIL_NODE = "Handrails"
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
            "arm_pivot": (0.0, g["rail_underside_y_m"] - g["arm_mount_drop_m"], (pool[2] + pool[3]) / 2 + g["arm_mount_dz_m"]),
            "lay": layout(p)}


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
    for name, dw in p["doorways"].items():
        shell = shell - door_cut(p, dw)
    return shell


def rib_positions(p: dict) -> list[float]:
    """The z of each bulkhead rib's centre: every `pitch_m` from `z_from_m` to `z_to_m`."""
    r = p["ribs"]
    n = int(math.floor((r["z_to_m"] - r["z_from_m"]) / r["pitch_m"] + 1e-9))
    return [r["z_from_m"] + i * r["pitch_m"] for i in range(n + 1)]


def rib_drop(p: dict, d: dict) -> float:
    """How far a rib hangs below the roof's inner surface, measured straight down (its depth along the slope's normal)."""
    return p["ribs"]["depth_m"] * math.sqrt(1.0 + d["slope"] ** 2)


def skylight_boxes(p: dict, margin: float = 0.0) -> list[bd.Shape]:
    """The skylight openings as boxes, each grown by `margin` metres in x and z."""
    h, sk = p["hall"], p["skylights"]
    out = []
    for side in (-1, 1):
        xa, xb = sorted((side * sk["x_from_m"], side * sk["x_to_m"]))
        for za, zb in sk["z_spans_m"]:
            out.append(bx(xa - margin, xb + margin, h["wall_height_m"] - 1.0, h["ridge_height_m"] + 2.0, za - margin, zb + margin))
    return out


def door_boxes(p: dict, margin: float) -> list[bd.Shape]:
    """Each doorway's opening as a box cut through the wall and the inside face's rib depth, grown by `margin` along the wall."""
    h = p["hall"]
    hw, L, t, dp = h["width_m"] / 2, h["length_m"], h["wall_m"], p["ribs"]["depth_m"]
    out = []
    for dw in p["doorways"].values():
        y0 = level_y(p, dw["level"])
        y1, a0, a1 = y0 + dw["height_m"], dw["at_m"] - dw["width_m"] / 2 - margin, dw["at_m"] + dw["width_m"] / 2 + margin
        if dw["wall"] == "port":
            out.append(bx(-hw - 0.1, -hw + dp + 0.1, y0, y1, a0, a1))
        elif dw["wall"] == "starboard":
            out.append(bx(hw - dp - 0.1, hw + 0.1, y0, y1, a0, a1))
        else:
            out.append(bx(a0, a1, y0, y1, L / 2 - dp - 0.1, L / 2 + 0.1))
    return out


def overlaps(a: bd.Shape, b: bd.Shape) -> bool:
    la, ha = bbox_mm(a)
    lb, hb = bbox_mm(b)
    return all(la[i] < hb[i] and lb[i] < ha[i] for i in range(3))


def ribs_solid(p: dict, d: dict) -> bd.Shape:
    """The bulkhead ribs: a ring of `width_m` x `depth_m` on the hall's inside face, up each wall and over the roof, one at each
    pitch step. Each is cut where it would meet a skylight opening (grown by `skylight_margin_m`), a doorway, anything on the
    terraces, or the roof's ridge strip over the gantry (`ridge_gap_m` each side of the centreline)."""
    h, r = p["hall"], p["ribs"]
    hw, wh, rh, s, dp = h["width_m"] / 2, h["wall_height_m"], h["ridge_height_m"], d["slope"], r["depth_m"]
    dv = rib_drop(p, d)
    inner = [(-hw, 0.0), (hw, 0.0), (hw, wh), (0.0, rh), (-hw, wh)]
    yw = wh + s * dp - dv
    core = [(-hw + dp, -1.0), (hw - dp, -1.0), (hw - dp, yw), (0.0, rh - dv), (-hw + dp, yw)]
    cutters = skylight_boxes(p, r["skylight_margin_m"]) + door_boxes(p, 0.1)
    cutters.append(bx(-r["ridge_gap_m"], r["ridge_gap_m"], wh - 1.0, rh + 1.0, -h["length_m"] / 2, h["length_m"] / 2))
    cutters += [sh for shapes in terrace_solids(p, d["lay"]).values() for sh in shapes]
    pieces = []
    for z in rib_positions(p):
        rib = prism_z(inner, z - r["width_m"] / 2, z + r["width_m"] / 2) - prism_z(core, z - r["width_m"] / 2 - 0.1, z + r["width_m"] / 2 + 0.1)
        for c in cutters:
            if overlaps(rib, c):
                rib = rib - c
        pieces.append(rib)
    out = pieces[0]
    for pc in pieces[1:]:
        out = out + pc
    return out


def skylight_panes(p: dict) -> bd.Shape:
    """One thin sloped pane per skylight, laid in the opening at the roof's mid-thickness (a sloped slab, `thickness_m` thick)."""
    h, sk, t = p["hall"], p["skylights"], p["panes"]["thickness_m"]
    mid = h["roof_m"] / 2
    m = p["panes"]["inset_m"]
    pane = None
    for side in (-1, 1):
        xa, xb = sorted((side * sk["x_from_m"], side * sk["x_to_m"]))
        pts = [(xa, roof_y(p, xa) + mid - t / 2), (xb, roof_y(p, xb) + mid - t / 2), (xb, roof_y(p, xb) + mid + t / 2), (xa, roof_y(p, xa) + mid + t / 2)]
        for za, zb in sk["z_spans_m"]:
            pc = prism_z(pts, za + m, zb - m)
            pane = pc if pane is None else pane + pc
    return pane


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


def level_y(p: dict, name: str) -> float:
    return 0.0 if name == "deck" else p["terraces"][name]["y_m"]


def door_cut(p: dict, dw: dict) -> bd.Shape:
    """The opening through a wall: the wall's thickness plus a little either side."""
    h = p["hall"]
    hw, L, t = h["width_m"] / 2, h["length_m"], h["wall_m"]
    y0 = level_y(p, dw["level"])
    y1, a0, a1 = y0 + dw["height_m"], dw["at_m"] - dw["width_m"] / 2, dw["at_m"] + dw["width_m"] / 2
    if dw["wall"] == "port":
        return bx(-hw - t - 0.1, -hw + 0.1, y0, y1, a0, a1)
    if dw["wall"] == "starboard":
        return bx(hw - 0.1, hw + t + 0.1, y0, y1, a0, a1)
    return bx(a0, a1, y0, y1, L / 2 - 0.1, L / 2 + t + 0.1)


def door_anchor(p: dict, dw: dict) -> tuple[float, float, float]:
    h = p["hall"]
    hw, L = h["width_m"] / 2, h["length_m"]
    y, off = level_y(p, dw["level"]), 0.6
    return {"port": (-hw + off, y, dw["at_m"]), "starboard": (hw - off, y, dw["at_m"]), "stern": (dw["at_m"], y, L / 2 - off)}[dw["wall"]]


def stair(p: dict, st: dict) -> dict:
    """A stair run: its footprint [x0, x1, z0, z1], the equal rise, and each step as (x0, x1, z0, z1, top y), solid down to `base`."""
    tr = p["terraces"]
    y0, y1 = level_y(p, st["from"]), level_y(p, st["to"])
    n = math.ceil((y1 - y0) / tr["riser_max_m"] - 1e-9)
    riser, run, w = (y1 - y0) / n, n * tr["tread_m"], tr["stair_width_m"]
    sgn = 1 if st["dir"][0] == "+" else -1
    start = st["edge"] - run if st["meets"] == "top" else st["edge"]
    steps = []
    for i in range(n):
        a, b = start + i * tr["tread_m"], start + (i + 1) * tr["tread_m"]
        top = y0 + (i + 1) * riser
        steps.append((st["across"], st["across"] + w, a, b, top) if st["dir"][1] == "z" else (a, b, st["across"], st["across"] + w, top))
    foot = (steps[0][0], steps[-1][1], steps[0][2], steps[-1][3]) if st["dir"][1] == "x" else (st["across"], st["across"] + w, start, start + run)
    assert sgn == 1, "stairs climb toward +x or +z"
    return {"n": n, "riser": riser, "run": run, "start": start, "end": start + run, "steps": steps, "foot": foot,
            "y0": y0, "y1": y1, "base": level_y(p, st["base"]), "dir": st["dir"], "across": (st["across"], st["across"] + w)}


def layout(p: dict) -> dict:
    """Level rectangles (with the top one's x start following the stairs that reach it) and the stair runs."""
    tr = p["terraces"]
    rects = {n: list(tr[n]["rect_m"]) for n in ("lower", "mid", "top")}
    stairs = {n: stair(p, st) for n, st in p["stairs"].items()}
    rects["top"][0] = stairs["mid_to_top"]["end"]
    return {"rects": rects, "stairs": stairs}


def inside(r: list, x: float, z: float, m: float = 0.0) -> bool:
    return r[0] + m <= x <= r[1] - m and r[2] + m <= z <= r[3] - m


def station_box(p: dict, name: str) -> tuple[float, float, float, float, float, float]:
    """(x0, x1, y0, y1, z0, z1) of a station's block."""
    s = p["stations"][name]
    x0, x1, z0, z1, h = s["box_m"]
    y0 = level_y(p, s["level"]) + s.get("raise_m", 0.0)
    if name == "map_table" and p["map_table_form"] == "dish":
        y0 -= p["map_dish"]["recess_m"]
    return (x0, x1, y0, y0 + h, z0, z1)


def dish_rects(p: dict) -> tuple[list, list]:
    """(the dish's rectangle, the bench ring's outer rectangle) when the map table is a dish."""
    x0, x1, z0, z1, _ = p["stations"]["map_table"]["box_m"]
    mx, mz = p["map_dish"]["margin_m"]
    r = p["map_dish"]["rim_m"]
    dish = [x0 - mx, x1 + mx, z0 - mz, z1 + mz]
    return dish, [dish[0] - r, dish[1] + r, dish[2] - r, dish[3] + r]


def rail_paths(p: dict, lay: dict) -> dict[str, list[tuple[float, float, float]]]:
    """The handrail paths in metres (scene frame, Y up): the floor line each rail follows, by run name.

    Terrace edges (mid: toward the hall and round its east edge; lower: toward the hall and its west end, the open edges of the
    two galleries), with gaps where the stairs reach them, and both sides of every stair run along its nosing line. The lab
    (top level) is walled in glass on its open edges and has none.
    """
    tr, rl = p["terraces"], p["rails"]
    ins, sins = rl["edge_inset_m"], rl["stair_inset_m"]
    out: dict[str, list[tuple[float, float, float]]] = {}
    x0, x1, z0, z1 = lay["rects"]["mid"]
    y = tr["mid"]["y_m"]
    a, b = lay["stairs"]["deck_to_mid"]["across"]
    c, e = lay["stairs"]["mid_to_top"]["across"]
    zb, xe = z0 + ins, x1 - ins
    out["mid_bow_west"] = [(x0 + ins, y, zb), (a, y, zb)]
    out["mid_bow_east"] = [(b, y, zb), (xe, y, zb), (xe, y, c)]
    out["mid_east_stern"] = [(xe, y, e), (xe, y, z1 - ins)]
    x0, x1, z0, z1 = lay["rects"]["lower"]
    y = tr["lower"]["y_m"]
    a, b = lay["stairs"]["deck_to_lower"]["across"]
    zb, xw = z0 + ins, x0 + ins
    out["lower_bow_west"] = [(xw, y, lay["rects"]["mid"][2] - ins), (xw, y, zb), (a, y, zb)]
    out["lower_bow_east"] = [(b, y, zb), (x1 - ins, y, zb)]
    for name, sd in lay["stairs"].items():
        t, r = tr["tread_m"], sd["riser"]
        for side in ("a", "b"):
            line = sd["across"][0] + sins if side == "a" else sd["across"][1] - sins
            prof = [(sd["start"], sd["y0"] + r), (sd["end"] - t, sd["y1"]), (sd["end"], sd["y1"])]
            out[f"stair_{name}_{side}"] = [(line, y_, s_) if sd["dir"][1] == "z" else (s_, y_, line) for s_, y_ in prof]
    return out


def to_builder(v: tuple[float, float, float]) -> tuple[float, float, float]:
    """A scene point in metres (Y up) as the handrail builder's frame in mm (Z up; the scene's +Z is the builder's -Y)."""
    return (mm(v[0]), -mm(v[2]), mm(v[1]))


def from_builder(v) -> tuple[float, float, float]:
    """A builder vector (mm, Z up) as scene mm (Y up)."""
    return (float(v[0]), float(v[2]), -float(v[1]))


def handrails(p: dict, lay: dict) -> dict:
    """The built handrail of every run, by name (cadkit.handrail, M38.6): parts, collision boxes and post bases."""
    rl, tr = p["rails"], p["terraces"]
    return {n: build_handrail([to_builder(v) for v in path], height_mm=mm(tr["rail_height_m"]), post_pitch_mm=mm(tr["rail_post_pitch_m"]),
                              intermediate_rails=rl["intermediate_rails"], kick_plate=rl["kick_plate"], sides=rl["sides"])
            for n, path in rail_paths(p, lay).items()}


def rail_parts(rails: dict) -> list[Solid]:
    """One solid per named part (top rail, posts, intermediate rails, kick plate) over every run, in the scene frame, by role."""
    out = []
    for part, role in HANDRAIL_ROLES.items():
        shapes = [at(h.parts[part].shape, rx=-90.0) for h in rails.values() if part in h.parts]
        out.append(Solid(bd.Compound(shapes), role))
    return out


def terrace_solids(p: dict, lay: dict) -> dict[str, list[bd.Shape]]:
    """Terraces, stairs, lab (slab, posts, glass), stations and the gathering ring, by palette role."""
    tr = p["terraces"]
    by: dict[str, list[bd.Shape]] = {}
    def add(role: str, shape: bd.Shape) -> None:
        by.setdefault(role, []).append(shape)
    r = lay["rects"]
    add("concrete", bx(r["lower"][0], r["lower"][1], 0.0, tr["lower"]["y_m"], r["lower"][2], r["lower"][3]))
    mid = bx(r["mid"][0], r["mid"][1], 0.0, tr["mid"]["y_m"], r["mid"][2], r["mid"][3])
    if p["map_table_form"] == "dish":
        dish, outer = dish_rects(p)
        ym, rc, rim = tr["mid"]["y_m"], p["map_dish"]["recess_m"], p["map_dish"]["rim_m"]
        mid = mid - bx(dish[0], dish[1], ym - rc, ym + 1.0, dish[2], dish[3])
        add("upholstery", bx(outer[0], outer[1], ym, ym + rim, outer[2], outer[3]) - bx(dish[0], dish[1], ym - 1.0, ym + 1.0, dish[2], dish[3]))
    add("concrete", mid)
    for name, sd in lay["stairs"].items():
        for x0, x1, z0, z1, top in sd["steps"]:
            add("deck", bx(x0, x1, sd["base"], top, z0, z1))
    tp = r["top"]
    y3, sl = tr["top"]["y_m"], tr["top"]["slab_m"]
    add("deck", bx(tp[0], tp[1], y3 - sl, y3, tp[2], tp[3]))
    pm = tr["top"]["post_m"]
    for px, pz in ((tp[0] + pm / 2, tp[2] + pm / 2), (tp[0] + pm / 2, tp[3] - pm / 2), (tp[1] - pm / 2, tp[2] + pm / 2)):
        add("interior_dark", bx(px - pm / 2, px + pm / 2, tr["lower"]["y_m"], y3 - sl, pz - pm / 2, pz + pm / 2))
    gh, gm = tr["top"]["glass_height_m"], tr["top"]["glass_m"]
    st = lay["stairs"]["mid_to_top"]
    add("glass", bx(tp[0], tp[1], y3, y3 + gh, tp[2], tp[2] + gm))                          # toward the hall (bow side)
    add("glass", bx(tp[0], tp[0] + gm, y3, y3 + gh, st["across"][1], tp[3]))               # toward the mid terrace, open at the stairs
    for name, s in p["stations"].items():
        x0, x1, y0, y1, z0, z1 = station_box(p, name)
        add(s["role"], bx(x0, x1, y0, y1, z0, z1))
    gp = p["gathering_point"]
    cx, cz = gp["centre_m"]
    ro, ri = gp["radius_m"] + gp["bar_m"] / 2, gp["radius_m"] - gp["bar_m"] / 2
    step = 15
    for a in range(0, 360, step):
        mid_a = a + step / 2
        if abs((mid_a - 180 + 180) % 360 - 180) < gp["gap_deg"] / 2:                          # the opening faces -x, toward the pool
            continue
        a0, a1 = math.radians(a), math.radians(a + step)
        pts = [(cx + ri * math.cos(a0), cz + ri * math.sin(a0)), (cx + ro * math.cos(a0), cz + ro * math.sin(a0)),
               (cx + ro * math.cos(a1), cz + ro * math.sin(a1)), (cx + ri * math.cos(a1), cz + ri * math.sin(a1))]
        add("indicator_warn", prism_y(pts, 0.0, 0.03))
    return by


def solid_boxes(p: dict, lay: dict) -> list[tuple[str, tuple[float, float, float, float, float, float]]]:
    """Axis-aligned bounds of the things a sight line must not pass through: (name, (x0, x1, y0, y1, z0, z1))."""
    tr = p["terraces"]
    r = lay["rects"]
    out = [("lower", (r["lower"][0], r["lower"][1], 0.0, tr["lower"]["y_m"], r["lower"][2], r["lower"][3])),
           ("mid", (r["mid"][0], r["mid"][1], 0.0, tr["mid"]["y_m"], r["mid"][2], r["mid"][3])),
           ("lab_slab", (r["top"][0], r["top"][1], tr["top"]["y_m"] - tr["top"]["slab_m"], tr["top"]["y_m"], r["top"][2], r["top"][3]))]
    for n, sd in lay["stairs"].items():
        out.append((n, (sd["foot"][0], sd["foot"][1], sd["base"], sd["y1"], sd["foot"][2], sd["foot"][3])))
    for name in p["stations"]:
        out.append((name, station_box(p, name)))
    return out


def segment_clear(a: tuple, b: tuple, boxes: list, skip: str = "") -> str:
    """The name of the first box the segment a-b passes through, or '' if it is clear (sampled every 5 cm)."""
    n = max(2, int(math.dist(a, b) / 0.05))
    for i in range(1, n):
        t = i / n
        x, y, z = (a[k] + (b[k] - a[k]) * t for k in range(3))
        for name, (x0, x1, y0, y1, z0, z1) in boxes:
            if name != skip and x0 < x < x1 and y0 < y < y1 and z0 < z < z1:
                return name
    return ""


def walkable_samples(p: dict, d: dict, lay: dict, step: float = 0.25):
    """Yield (x, z, surface y, where) over every surface a player walks on, kept a capsule radius off edges and walls."""
    h, tr = p["hall"], p["terraces"]
    hw, L = h["width_m"] / 2, h["length_m"]
    rad = PLAYER_RADIUS_M
    r = lay["rects"]
    def frange(a: float, b: float):
        v = a
        while v <= b + 1e-9:
            yield v
            v += step
    foots = [sd["foot"] for sd in lay["stairs"].values()]
    for x in frange(-hw + rad, hw - rad):
        for z in frange(-L / 2 + rad, L / 2 - rad):
            if any(inside(r[n], x, z) for n in ("lower", "mid")) or any(inside(list(f), x, z) for f in foots):
                continue
            yield x, z, 0.0, "deck"
    for n in ("lower", "mid", "top"):
        x0, x1, z0, z1 = r[n]
        for x in frange(x0 + rad, x1 - rad):
            for z in frange(z0 + rad, z1 - rad):
                yield x, z, tr[n]["y_m"], n
    for name, sd in lay["stairs"].items():
        for x0, x1, z0, z1, top in sd["steps"]:
            yield (x0 + x1) / 2, (z0 + z1) / 2, top, name


def overheads(p: dict, d: dict, lay: dict) -> list[tuple[str, list, float]]:
    """Things above a walker: (name, [x0, x1, z0, z1], underside y). The roof is separate (it slopes)."""
    tr, g = p["terraces"], p["gantry"]
    cx, cz = d["pool_c"]
    px, py, pz = d["arm_pivot"]
    ru = g["rail_underside_y_m"]
    hs = g["hook_size_m"]
    r = lay["rects"]["top"]
    return [("lab_slab", r, tr["top"]["y_m"] - tr["top"]["slab_m"]),
            ("hook", [-hs / 2, hs / 2, cz - hs / 2, cz + hs / 2], ru - g["hook_stack_m"]),
            ("arm_forearm", [px - 0.15, px + 0.15, pz + g["arm_reach_m"] * 0.4 - 0.3, pz + g["arm_reach_m"] * 0.4], py - g["arm_drop_m"]),
            ("trolley", [-g["rail_x_m"], g["rail_x_m"], cz - g["trolley_length_m"] / 2, cz + g["trolley_length_m"] / 2], ru - g["trolley_depth_m"])]


def check_far_end(p: dict, d: dict, lay: dict) -> dict:
    tr, h = p["terraces"], p["hall"]
    hw, L = h["width_m"] / 2, h["length_m"]
    need = tr["head_clearance_m"]
    r, stairs = lay["rects"], lay["stairs"]
    levels = {"deck": 0.0, **{n: tr[n]["y_m"] for n in ("lower", "mid", "top")}}
    report: dict = {"top_x_from_m": round(r["top"][0], 3), "stairs": {n: {"steps": s["n"], "riser_m": round(s["riser"], 3), "run_m": round(s["run"], 2)} for n, s in stairs.items()}}
    # the levels sit inside the hall and clear of the pool
    x0, x1, z0, z1 = d["pool"]
    for n in ("lower", "mid", "top"):
        a = r[n]
        expect(a[0] >= -hw - 1e-6 and a[1] <= hw + 1e-6 and a[2] >= -L / 2 and a[3] <= L / 2 + 1e-6, f"the {n} terrace is not inside the hall")
        expect(a[2] > z1 + p["walkway_min_m"], f"the {n} terrace is less than {p['walkway_min_m']} m from the pool")
    expect(tr["top"]["y_m"] - tr["top"]["slab_m"] - tr["lower"]["y_m"] >= need, "under the lab the lower terrace has less head clearance than wanted")
    # stairs: every run meets its upper level and leaves its lower one, and every level is reached from the deck
    reach = {"deck"}
    for n, st in p["stairs"].items():
        sd = stairs[n]
        up = r[st["to"]]
        lo = r.get(st["from"])
        lo_rise = sd["riser"]
        expect(lo_rise <= tr["riser_max_m"] + 1e-9, f"stairs {n}: riser {lo_rise:.3f} m is over {tr['riser_max_m']} m")
        a, b = sd["across"]
        if st["dir"] == "+z":
            expect(abs(up[2] - sd["end"]) < 1e-6 and up[0] - 1e-6 <= a and b <= up[1] + 1e-6, f"stairs {n} do not meet the {st['to']} level's edge")
        else:
            expect(abs(up[0] - sd["end"]) < 1e-6 and up[2] - 1e-6 <= a and b <= up[3] + 1e-6, f"stairs {n} do not meet the {st['to']} level's edge")
        if lo is None:                                              # from the deck: the run's foot is on clear deck
            f = sd["foot"]
            for other in ("lower", "mid"):
                o = r[other]
                if other == st["to"]:
                    continue
                expect(f[1] <= o[0] or f[0] >= o[1] or f[3] <= o[2] or f[2] >= o[3], f"stairs {n} stand in the {other} terrace")
            expect(f[2] >= z1 + p["walkway_min_m"], f"stairs {n} start too close to the pool")
        else:
            expect(abs(lo[1] - sd["start"]) < 1e-6 and lo[2] - 1e-6 <= a and b <= lo[3] + 1e-6, f"stairs {n} do not leave the {st['from']} level's edge")
    changed = True
    while changed:
        changed = False
        for n, st in p["stairs"].items():
            if st["from"] in reach and st["to"] not in reach:
                reach.add(st["to"]); changed = True
    expect(reach == set(levels), f"stairs do not connect every level; cut off: {sorted(set(levels) - reach)}")
    # the stations stand on their levels; the doorways open onto theirs
    for name, s in p["stations"].items():
        x0_, x1_, _, _, z0_, z1_ = station_box(p, name)
        if s["level"] == "deck":
            for o in ("lower", "mid"):
                expect(not (x0_ < r[o][1] and x1_ > r[o][0] and z0_ < r[o][3] and z1_ > r[o][2]), f"station {name} is inside the {o} terrace")
        else:
            expect(inside(r[s["level"]], x0_, z0_) and inside(r[s["level"]], x1_, z1_), f"station {name} is not on the {s['level']} level")
    for name, dw in p["doorways"].items():
        expect(dw["height_m"] >= need, f"doorway {name} is {dw['height_m']} m high; {need} m is wanted")
        a0, a1 = dw["at_m"] - dw["width_m"] / 2, dw["at_m"] + dw["width_m"] / 2
        if dw["level"] != "deck":
            lv = r[dw["level"]]
            ok = {"port": abs(lv[0] + hw) < 1e-6 and lv[2] <= a0 and a1 <= lv[3], "starboard": abs(lv[1] - hw) < 1e-6 and lv[2] <= a0 and a1 <= lv[3],
                  "stern": abs(lv[3] - L / 2) < 1e-6 and lv[0] <= a0 and a1 <= lv[1]}[dw["wall"]]
            expect(ok, f"doorway {name} is not on the wall of the {dw['level']} level")
        else:
            for o in ("lower", "mid"):
                lv = r[o]
                touches = {"port": lv[0] <= -hw + 0.7 and a1 > lv[2] and a0 < lv[3], "starboard": lv[1] >= hw - 0.7 and a1 > lv[2] and a0 < lv[3],
                           "stern": lv[3] >= L / 2 - 0.7 and a1 > lv[0] and a0 < lv[1]}[dw["wall"]]
                expect(not touches, f"doorway {name} opens onto the {o} terrace, not the deck")
    # head clearance wherever players walk: sampled over every walkable surface
    clear_min, where = 1e9, ""
    for x, z, y, level in walkable_samples(p, d, lay):
        roof = min(roof_y(p, x - PLAYER_RADIUS_M), roof_y(p, x + PLAYER_RADIUS_M), roof_y(p, x)) - rib_drop(p, d)
        best, who = roof - y, "roof ribs"
        for oname, ov, uy in overheads(p, d, lay):
            if ov[0] - PLAYER_RADIUS_M < x < ov[1] + PLAYER_RADIUS_M and ov[2] - PLAYER_RADIUS_M < z < ov[3] + PLAYER_RADIUS_M and uy > y - 0.01:
                if uy - y < best:
                    best, who = uy - y, oname
        if best < clear_min:
            clear_min, where = best, f"{level} at x {x:.2f}, z {z:.2f} under {who}"
    expect(clear_min >= need, f"head clearance is {clear_min:.2f} m at {where}; {need} m is wanted")
    report["least_head_clearance_m"] = round(clear_min, 2)
    # the maintenance terminal faces the sub: its operator sees the arm and the hung sub
    boxes = solid_boxes(p, lay)
    eye = tuple(p["maintenance_eye_m"])
    expect(station_box(p, "maintenance_terminal")[4] > eye[2] - 3 and eye[2] > station_box(p, "maintenance_terminal")[5],
           "the maintenance operator does not stand behind the terminal, facing the pool")
    cx, cz = d["pool_c"]
    vh = vehicle_dims(p["vehicles"]["workhorse"])["height"]
    for what, target in (("arm", d["arm_pivot"]), ("hung sub", (cx, p["gantry"]["hang_height_m"] + vh / 2, cz))):
        hit = segment_clear(eye, target, boxes, skip="maintenance_terminal")
        expect(not hit, f"the maintenance terminal has no line of sight to the {what}: {hit} is in the way")
    if p["map_table_form"] == "dish":
        dish, outer = dish_rects(p)
        expect(outer[0] >= r["mid"][0] + 0.9 and outer[1] <= r["mid"][1] - 0.9 and outer[2] >= r["mid"][2] + 0.9 and outer[3] <= r["mid"][3] - 0.9,
               "the dish's rim bench leaves no walkway round it on the mid terrace")
    gp = p["gathering_point"]
    ext = gp["radius_m"] + gp["bar_m"] / 2
    gx, gz = gp["centre_m"]
    expect(gx - ext >= x1 and gx + ext <= hw and z0 <= gz - ext and gz + ext <= z1, "the gathering point is not on the deck beside the pool")
    return report


def check(p: dict, d: dict, shell: bd.Shape, floor: bd.Shape, leaves: bd.Shape, rails: bd.Shape, ribs: bd.Shape, panes: bd.Shape, hand: dict) -> dict:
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
    report["far_end"] = check_far_end(p, d, d["lay"])
    report["ribs"] = check_ribs(p, d, shell, rails, ribs, panes, hand)
    return report


def check_ribs(p: dict, d: dict, shell: bd.Shape, rails: bd.Shape, ribs: bd.Shape, panes: bd.Shape, hand: dict) -> dict:
    """No rib meets a skylight opening, a doorway, a terrace, a stair, a station, the gantry or the shell, and the head clearance
    (checked in `check_far_end` with the ribs' drop taken off the roof) holds."""
    for i, c in enumerate(skylight_boxes(p)):
        expect(vol(ribs, c) < 1.0, f"a rib runs through skylight opening {i}")
        expect(vol(panes, c) > 1.0, f"skylight opening {i} has no pane")
    for i, c in enumerate(door_boxes(p, 0.0)):
        expect(vol(ribs, c) < 1.0, f"a rib runs through doorway {i}")
    for role, shapes in terrace_solids(p, d["lay"]).items():
        for sh in shapes:
            if overlaps(ribs, sh):
                expect(vol(ribs, sh) < 1.0, f"a rib runs through a terrace, stair or station part ({role})")
    expect(vol(ribs, rails) < 1.0, "a rib runs through the gantry")
    for solid in rail_parts(hand):
        expect(vol(ribs, solid.shape) < 1.0, f"a rib runs through a handrail ({solid.role})")
    expect(vol(ribs, shell) < 1.0, "the ribs sink into the hall shell")
    expect(vol(panes, shell) < 1.0, "a skylight pane overlaps the roof")
    n = len(rib_positions(p))
    return {"count": n, "pitch_m": p["ribs"]["pitch_m"], "drop_m": round(rib_drop(p, d), 3)}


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
    for name in p["stations"]:
        x0_, x1_, y0_, _, z0_, z1_ = station_box(p, name)
        out[f"station_{name}"] = ((x0_ + x1_) / 2, level_y(p, p["stations"][name]["level"]), (z0_ + z1_) / 2)
    gx, gz = p["gathering_point"]["centre_m"]
    out["gathering_point"] = (gx, 0.0, gz)
    for name, dw in p["doorways"].items():
        out[f"doorway_{name}"] = door_anchor(p, dw)
    for name, (lx, lz) in p["level_anchor_m"].items():
        out[f"level_{name}"] = (lx, level_y(p, name), lz)
    return out


PLAN_CUT_M: float = 1.0   # a plan's section cut stands this far over its level's walking surface


def cameras(p: dict, d: dict) -> list[dict]:
    cz = d["pool_c"][1]
    return [
        {"name": "hall_from_stern", "pos": [5.0, 3.0, 17.0], "look_at": [0.0, 2.0, cz], "fov": 70.0, "light": "day", "reach": 60},
        {"name": "eye_level_pool_edge", "pos": [7.5, 1.7, cz + 9.0], "look_at": [0.0, 1.5, cz - 2.0], "fov": 75.0, "light": "day", "reach": 60},
        {"name": "gantry_close", "pos": [3.5, 5.0, cz + 8.0], "look_at": [0.0, 8.0, cz], "fov": 60.0, "light": "day", "reach": 60},
        {"name": "terraces_from_pool", "pos": [-6.0, 2.2, -3.0], "look_at": [3.0, 3.0, 14.0], "fov": 80.0, "light": "day", "reach": 60},
        {"name": "map_terrace_eye", "pos": [-2.0, 4.6, 10.0], "look_at": [-1.0, 3.0, -9.0], "fov": 75.0, "light": "day", "reach": 60},
        {"name": "lower_terrace_eye", "pos": [4.0, 2.9, 7.0], "look_at": [9.0, 2.0, 17.0], "fov": 75.0, "light": "day", "reach": 60},
        {"name": "top", "pos": [0.0, 40.0, 0.5], "look_at": [0.0, 0.0, 0.0], "fov": 45.0, "light": "day", "reach": 80},
        # M38.3 paint-over views (#2478), framed like the guides: layout_terraces.jpg (a section from inside the port wall, bow to the left)
        # and eye_level.jpg (a standing view from the pool's port side).
        {"name": "layout_terraces", "pos": [-10.6, 5.5, 0.0], "look_at": [0.0, 3.5, 0.0], "fov": 75.0, "light": "day", "reach": 80},
        {"name": "eye_level", "pos": [-9.5, 1.7, -2.0], "look_at": [0.0, 3.0, 4.0], "fov": 85.0, "light": "day", "reach": 60},
        {"name": "map_table_to_sub", "pos": [-5.9, level_y(p, "mid") + 1.6, 11.6], "look_at": [0.0, 2.5, cz], "fov": 75.0, "light": "day", "reach": 60},
        # One plan view per level: an orthographic camera far overhead, with a section cut (cut_y, tests/scene_shot.gd) a little
        # over the level's walking surface (head height, so the stations on it show), so only that level and what is under it is drawn.
        {"name": "plan_deck", "pos": [0.0, 40.0, 0.0], "look_at": [0.0, 0.0, 0.0], "ortho": 40.0, "light": "day", "reach": 80, "cut_y": level_y(p, "deck") + PLAN_CUT_M},
        {"name": "plan_lower", "pos": [0.0, 40.0, 0.0], "look_at": [0.0, 0.0, 0.0], "ortho": 40.0, "light": "day", "reach": 80, "cut_y": level_y(p, "lower") + PLAN_CUT_M},
        {"name": "plan_mid", "pos": [0.0, 40.0, 0.0], "look_at": [0.0, 0.0, 0.0], "ortho": 40.0, "light": "day", "reach": 80, "cut_y": level_y(p, "mid") + PLAN_CUT_M},
        {"name": "plan_top", "pos": [0.0, 40.0, 0.0], "look_at": [0.0, 0.0, 0.0], "ortho": 40.0, "light": "day", "reach": 80, "cut_y": level_y(p, "top") + PLAN_CUT_M},
    ]


def build() -> dict:
    p = load()
    d = derived(p)
    shell = hall_shell(p, d)
    floor, leaves = floor_and_pool(p, d)
    rails, trolley, hook, arm = gantry(p, d)
    ribs = ribs_solid(p, d)
    panes = skylight_panes(p)
    hand = handrails(p, d["lay"])
    report = check(p, d, shell, floor, leaves, rails, ribs, panes, hand)
    out = out_dir(GROUP, SLUG)
    hall = export_solids_glb([Solid(shell, "hull_metal"), Solid(floor, "interior_panel")], out / f"{SLUG}.glb", "ExpeditionDeckGreyBox")
    fit = export_solids_glb([Solid(leaves, "hull_metal"), Solid(rails, "interior_dark"), Solid(trolley, "trim_black"), Solid(hook, "control_interface"),
                             Solid(arm["base"] + arm["boom"] + arm["fore"], "control_interface")], out / f"{SLUG}_fittings.glb", "Fittings")
    ter_solids = [Solid(sh, role) for role, v in terrace_solids(p, d["lay"]).items() for sh in v]
    ter = export_solids_glb(ter_solids, out / f"{SLUG}_terraces.glb", "Terraces")
    hand_part = export_solids_glb(rail_parts(hand), out / f"{SLUG}_handrails.glb", "Handrails")
    rib_part = export_solids_glb([Solid(ribs, "coat_green")], out / f"{SLUG}_ribs.glb", "Ribs")
    pane_part = export_solids_glb([Solid(panes, "glass")], out / f"{SLUG}_panes.glb", "Panes")
    posts = {n: Raw("PackedVector3Array(" + ", ".join(", ".join(f"{c / 1000:.5g}" for c in from_builder(b)) for b in h.post_bases) + ")") for n, h in hand.items()}
    meta = {"metadata/rail_height_m": p["terraces"]["rail_height_m"], "metadata/rail_post_pitch_m": p["terraces"]["rail_post_pitch_m"],
            **{f"metadata/posts_{n}": v for n, v in posts.items()}}
    s = Scene("ExpeditionDeckGreyBox", props=meta)
    s.node("Hall", instance=hall["glb"])
    s.node("Ribs", instance=rib_part["glb"])
    s.node("Panes", instance=pane_part["glb"])
    s.node("Terraces", instance=ter["glb"])
    s.node("Fittings", instance=fit["glb"])
    s.node(HANDRAIL_NODE, instance=hand_part["glb"])
    s.node("HandrailCollision", type_="StaticBody3D")
    for n, h in hand.items():
        for i, bx_ in enumerate(h.collision):
            run, up = np.array(from_builder(bx_.axes[0])), np.array(from_builder(bx_.axes[2]))
            sub = s.sub("BoxShape3D", f"{n}_{i}", {"size": (bx_.size[0] / 1000, bx_.size[2] / 1000, bx_.size[1] / 1000)})
            s.node(f"{n}_{i}", parent="HandrailCollision", type_="CollisionShape3D", props={"shape": sub})
            s.set(f"HandrailCollision/{n}_{i}", transform=Xform.frame(run, up, np.cross(run, up), tuple(v / 1000 for v in from_builder(bx_.center))))
    for name, pos in anchors(p, d).items():
        s.node(name, type_="Marker3D", props={"transform": Xform(origin=pos)})
    s.write(out / f"{SLUG}.tscn")
    review = out / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cameras(p, d), indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
    tris = hall["triangles"] + fit["triangles"] + ter["triangles"] + hand_part["triangles"] + rib_part["triangles"] + pane_part["triangles"]
    h = p["hall"]
    write_entry(GROUP, SLUG, {
        "kind": "hull",
        "summary": "Expedition ship operational deck grey box: a 22 x 38 m hall with a sloped roof (skylight openings either side of the gantry, none over it), "
                   "the moon pool sunk at the bow end (one size parameter) closed by a four-leaf iris, the overhead gantry rail with its trolley, hook "
                   "and module arm, and at the stern end three terraces (lower with lockers, gear wall, workbench; mid with the map table and display; "
                   "a glass-walled science lab over the lower one) linked by stairs, a maintenance terminal facing the sub, the launch gathering point, "
                   "and opening-only doorways (galley, berths, toilets, bridge stairs). Handrails (cadkit.handrail) on the mid and lower terrace edges and both sides of every stair, with collision boxes. Plain blocks; anchors for the pool, the iris, the rail ends, the arm mount, "
                   "the arm's targets, each station, each doorway, each level and the gathering point.",
        "tags": ["expedition ship", "deck", "hall", "moon pool", "iris", "gantry", "arm", "skylight", "terrace", "stairs", "lab", "map table", "doorway", "grey box"],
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
        "roles": {"walls_and_roof": "hull_metal (grey coat, coat_grey, once baked)", "deck": "interior_panel (worn paint, painted_steel)",
                  "ribs": "coat_green (green coat, look coat_green)", "skylight_panes": "glass", "lab_glass": "glass"},
    })
    return {"slug": SLUG, "triangles": tris, "report": report}
