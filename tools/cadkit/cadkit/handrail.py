"""Parametric handrail builder (M38.6, #2495).

`build_handrail(path, ...)` takes a polyline in 3D (mm, Z up: straight runs, corners, sloped stair runs) and returns
solids grouped by named part (`top_rail`, `intermediate_rails`, `posts`, `kick_plate`), each with a default palette
role, plus simple collision boxes.

Geometry rules:
- Rails are round (low-poly n-gon) tubes swept along the path with tangent-arc bends at the corners, not mitred boxes.
  A bend's radius is clamped so it never takes more than half of either neighbouring run.
- Each run is offset from the path along its own "up" (Z made perpendicular to the run), so on a stair slope the
  rail and posts keep a constant height measured normal to the tread line. Corners are mitred between those offsets
  (exact when the corner turns within one vertical plane, or is flat).
- `height_mm` is the height of the top of the top rail above the path.
- Posts stand at both tangent points of every corner and are spaced evenly in between, so the straight distance
  between neighbouring posts never exceeds `post_pitch_mm`. Each has a base flange.
- Collision is one oriented box per straight run, solid from the path up to the rail top: a capsule cannot catch on
  a tube, and no box is narrower than the post gap (a run shorter than the pitch is one box of its own length).
"""
from __future__ import annotations

import math
from dataclasses import dataclass, field

import build123d as bd
import numpy as np

from cadkit.solids import Solid, expect, ngon_prism

UP = np.array([0.0, 0.0, 1.0])
ENDS = ("capped", "wall_return")
ROLES = {"top_rail": "pipe_metal", "intermediate_rails": "pipe_metal", "posts": "hull_metal", "kick_plate": "trim_black"}


@dataclass
class CollisionBox:
    center: tuple[float, float, float]      # mm
    size: tuple[float, float, float]        # mm, along `axes[0]`, `axes[1]`, `axes[2]`
    axes: tuple[tuple[float, float, float], tuple[float, float, float], tuple[float, float, float]]  # run, across, up
    top: float                              # mm, the height of the box's top face above the path, along its up axis


@dataclass
class Handrail:
    parts: dict[str, Solid]
    collision: list[CollisionBox]
    top_rail_path: list[tuple[float, float, float]]   # the centreline vertices of the top rail (before bends)
    post_bases: list[tuple[float, float, float]]
    post_length_mm: float
    params: dict = field(default_factory=dict)


def _v(p) -> np.ndarray:
    return np.asarray(p, dtype=float)


def _unit(a: np.ndarray) -> np.ndarray:
    n = np.linalg.norm(a)
    return a / n if n > 1e-12 else a


def _up_for(d: np.ndarray) -> np.ndarray:
    """Z made perpendicular to the run direction `d`: the normal to the tread line."""
    return _unit(UP - np.dot(UP, d) * d)


def _loc(origin: np.ndarray, z_dir: np.ndarray, x_dir: np.ndarray | None = None) -> bd.Location:
    kw = {"x_dir": tuple(x_dir)} if x_dir is not None else {}
    return bd.Location(bd.Plane(origin=tuple(origin), z_dir=tuple(z_dir), **kw))


def _offset_vertices(pts: list[np.ndarray], offset: float) -> tuple[list[np.ndarray], list[np.ndarray]]:
    """Move each vertex up by `offset` normal to the runs it joins. Returns the vertices and each run's up vector."""
    dirs = [_unit(pts[i + 1] - pts[i]) for i in range(len(pts) - 1)]
    ups = [_up_for(d) for d in dirs]
    out = []
    for i, p in enumerate(pts):
        if i == 0:
            w = ups[0]
        elif i == len(pts) - 1:
            w = ups[-1]
        else:
            w = _unit(ups[i - 1] + ups[i])
        n = ups[min(i, len(ups) - 1)] if i in (0, len(pts) - 1) else ups[i]
        scale = offset / max(np.dot(w, n), 1e-6)
        out.append(p + w * scale)
    return out, ups


def _fillets(vs: list[np.ndarray], radius: float) -> dict[int, tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, float]]:
    """Per interior vertex index: (tangent point in, arc midpoint, tangent point out, arc centre, bend radius)."""
    out = {}
    for i in range(1, len(vs) - 1):
        d1 = _unit(vs[i] - vs[i - 1])
        d2 = _unit(vs[i + 1] - vs[i])
        turn = math.acos(max(-1.0, min(1.0, float(np.dot(d1, d2)))))
        if turn < 1e-3:
            continue
        t = radius * math.tan(turn / 2)
        t = min(t, 0.5 * np.linalg.norm(vs[i] - vs[i - 1]), 0.5 * np.linalg.norm(vs[i + 1] - vs[i]))
        r = t / math.tan(turn / 2)
        a, b = vs[i] - d1 * t, vs[i] + d2 * t
        n = _unit(d2 - d1)
        centre = a + n * r
        mid = centre + _unit(vs[i] - centre) * r
        out[i] = (a, mid, b, centre, r)
    return out


def _wire(vs: list[np.ndarray], radius: float) -> bd.Wire:
    fil = _fillets(vs, radius)
    edges: list[bd.Edge] = []
    cur = vs[0]
    for i in range(1, len(vs)):
        if i in fil:
            a, m, b, _c, _r = fil[i]
            edges.append(bd.Edge.make_line(tuple(cur), tuple(a)))
            edges.append(bd.Edge.make_three_point_arc(tuple(a), tuple(m), tuple(b)))
            cur = b
        else:
            edges.append(bd.Edge.make_line(tuple(cur), tuple(vs[i])))
            cur = vs[i]
    return bd.Wire(edges)


def _sweep(profile: bd.Face, path: bd.Wire) -> bd.Shape:
    return bd.Solid.sweep(profile, path, transition=bd.Transition.RIGHT)


def _polygon_face(sides: int, radius: float, origin: np.ndarray, tangent: np.ndarray, x_dir: np.ndarray | None = None) -> bd.Face:
    return _loc(origin, tangent, x_dir) * bd.Face(bd.Wire.make_polygon(
        [bd.Vector(radius * math.cos(2 * math.pi * k / sides), radius * math.sin(2 * math.pi * k / sides), 0) for k in range(sides)],
        close=True))


def _dome(sides: int, radius: float, origin: np.ndarray, outward: np.ndarray) -> bd.Shape:
    """A low-poly rounded cap: two stepped rings closing the end of a tube."""
    def ring(r: float, z: float) -> bd.Wire:
        return bd.Wire.make_polygon([bd.Vector(r * math.cos(2 * math.pi * k / sides), r * math.sin(2 * math.pi * k / sides), z)
                                     for k in range(sides)], close=True)
    cap = bd.Solid.make_loft([ring(radius, 0.0), ring(radius * 0.75, radius * 0.4), ring(radius * 0.3, radius * 0.75)])
    return _loc(origin, outward) * cap


def _tube(vs: list[np.ndarray], radius: float, bend: float, sides: int, cap_start: bool, cap_end: bool) -> bd.Shape:
    wire = _wire(vs, bend)
    shape = _sweep(_polygon_face(sides, radius, vs[0], _unit(vs[1] - vs[0])), wire)
    for cap, p, d in ((cap_start, vs[0], _unit(vs[0] - vs[1])), (cap_end, vs[-1], _unit(vs[-1] - vs[-2]))):
        if cap:
            shape = shape + _dome(sides, radius, p, d)
    return shape


def _with_ends(pts: list[np.ndarray], start: str, end: str, wall_side: str, return_mm: float) -> list[np.ndarray]:
    """The path with a horizontal return at an end that meets a wall (towards `wall_side` of the direction of travel)."""
    sign = 1.0 if wall_side == "left" else -1.0
    out = [p.copy() for p in pts]
    if end == "wall_return":
        d = _unit(pts[-1] - pts[-2])
        side = _unit(np.cross(UP, d)) * sign
        out.append(pts[-1] + side * return_mm)
    if start == "wall_return":
        d = _unit(pts[1] - pts[0])
        side = _unit(np.cross(UP, d)) * sign
        out.insert(0, pts[0] + side * return_mm)
    return out


def build_handrail(path, height_mm: float = 1000.0, post_pitch_mm: float = 1200.0, intermediate_rails: int = 2,
                   kick_plate: bool = True, start: str = "capped", end: str = "capped", wall_side: str = "left",
                   rail_radius_mm: float = 20.0, post_radius_mm: float = 20.0, bend_radius_mm: float = 150.0,
                   return_mm: float = 200.0, kick_height_mm: float = 100.0, kick_thickness_mm: float = 6.0,
                   kick_clearance_mm: float = 20.0, sides: int = 8) -> Handrail:
    """Build a handrail along `path` (a list of (x, y, z) points in mm, at least two, the line the rail follows on the floor)."""
    pts = [_v(p) for p in path]
    expect(len(pts) >= 2, "handrail: the path needs at least two points")
    expect(all(np.linalg.norm(pts[i + 1] - pts[i]) > 1e-6 for i in range(len(pts) - 1)), "handrail: repeated path point")
    expect(start in ENDS and end in ENDS, f"handrail: end treatment must be one of {ENDS}")
    expect(wall_side in ("left", "right"), "handrail: wall_side is 'left' or 'right'")
    expect(height_mm > 2 * rail_radius_mm + kick_clearance_mm and post_pitch_mm > 0 and intermediate_rails >= 0,
           "handrail: height, pitch or rail count out of range")
    expect(bend_radius_mm > 2 * rail_radius_mm, "handrail: the bend radius must clear the rail tube")

    # The rail centreline sits one rail radius below the stated height, so the rail's top is at `height_mm`.
    centre_off = height_mm - rail_radius_mm
    full = _with_ends(pts, start, end, wall_side, return_mm)
    n_front = 1 if start == "wall_return" else 0
    top_vs, ups = _offset_vertices(full, centre_off)

    def rail_vs(off: float) -> list[np.ndarray]:
        return _offset_vertices(full, off)[0]

    cap_start, cap_end = start == "capped", end == "capped"
    parts: dict[str, Solid] = {}
    parts["top_rail"] = Solid(_tube(top_vs, rail_radius_mm, bend_radius_mm, sides, cap_start, cap_end), ROLES["top_rail"])

    if intermediate_rails:
        lo = kick_clearance_mm + (kick_height_mm if kick_plate else 0.0)
        step = (centre_off - lo) / (intermediate_rails + 1)
        tubes = [_tube(rail_vs(lo + step * (k + 1)), rail_radius_mm * 0.75, bend_radius_mm, sides, cap_start, cap_end)
                 for k in range(intermediate_rails)]
        parts["intermediate_rails"] = Solid(bd.Compound(tubes), ROLES["intermediate_rails"])

    # Posts: at both tangent points of each corner (and the arc midpoint if the chord is longer than the pitch),
    # evenly spaced between, always at the path's own ends (the free end of a wall return has none).
    fil = _fillets(top_vs, bend_radius_mm)
    n_back = 1 if end == "wall_return" else 0
    last = len(top_vs) - 1 - n_back                    # the vertex where the main path ends
    def lay_posts(pitch: float) -> list[tuple[np.ndarray, np.ndarray]]:
        stations: list[tuple[np.ndarray, np.ndarray]] = []        # (point on the rail centreline, the post's axis)
        # A wall return's post stands where its bend ends on the main run; a capped end's stands on the end vertex.
        stations.append((fil[n_front][2], ups[n_front]) if start == "wall_return" else (top_vs[0], ups[0]))
        for i in range(n_front + 1 if start == "wall_return" else 1, last if end == "wall_return" else len(top_vs) - 1):
            if i in fil:
                a, _m, b, c, r = fil[i]
                u0, u1 = a - c, b - c
                omega = math.acos(max(-1.0, min(1.0, float(np.dot(_unit(u0), _unit(u1))))))
                def arc_stations(k: int) -> list[tuple[np.ndarray, np.ndarray]]:
                    out_ = [(a, ups[i - 1])]
                    for j in range(1, k):
                        s_ = j / k
                        q = c + (math.sin((1 - s_) * omega) * u0 + math.sin(s_ * omega) * u1) / math.sin(omega)
                        out_.append((q, _unit((1 - s_) * ups[i - 1] + s_ * ups[i])))
                    out_.append((b, ups[i]))
                    return out_

                def widest(st: list[tuple[np.ndarray, np.ndarray]]) -> float:    # the biggest gap, at tops or at feet
                    feet_ = [t - u * centre_off for t, u in st]
                    return max(max(float(np.linalg.norm(y[0] - x[0])) for x, y in zip(st, st[1:])),
                               max(float(np.linalg.norm(y - x)) for x, y in zip(feet_, feet_[1:])))

                k = 1
                while widest(arc_stations(k)) > pitch and k < 64:    # extra posts on a long or steeply tilted bend
                    k += 1
                stations.extend(arc_stations(k)[:-1])
                stations.append((b, ups[i]))
        stations.append((fil[last][0], ups[last - 1]) if end == "wall_return" else (top_vs[-1], ups[-1]))
        posts_top: list[tuple[np.ndarray, np.ndarray]] = [stations[0]]
        for (p0, u0_), (p1, u1_) in zip(stations, stations[1:]):
            dist = float(np.linalg.norm(p1 - p0))
            n = max(1, math.ceil(dist / pitch - 1e-9))
            for k in range(1, n):
                posts_top.append((p0 + (p1 - p0) * (k / n), u0_))
            posts_top.append((p1, u1_))
        return posts_top

    posts_top = lay_posts(post_pitch_mm)
    post_bases: list[np.ndarray] = []
    post_shapes: list[bd.Shape] = []
    fl_r, fl_h = post_radius_mm * 2.0, 8.0
    for top, up in posts_top:
        base = top - up * centre_off
        post_bases.append(base)
        shaft = ngon_prism(sides, post_radius_mm, centre_off)
        flange = ngon_prism(sides, fl_r, fl_h)
        loc = _loc(base, up)
        post_shapes.append(loc * (shaft + flange))
    parts["posts"] = Solid(bd.Compound(post_shapes), ROLES["posts"])

    if kick_plate:
        off = kick_clearance_mm + kick_height_mm / 2
        kvs = rail_vs(off)
        wire = _wire(kvs, bend_radius_mm)
        d0 = _unit(kvs[1] - kvs[0])
        across = _unit(np.cross(d0, ups[0]))
        prof = _loc(kvs[0], d0, across) * bd.Face(bd.Wire.make_polygon(
            [bd.Vector(-kick_thickness_mm / 2, -kick_height_mm / 2, 0), bd.Vector(kick_thickness_mm / 2, -kick_height_mm / 2, 0),
             bd.Vector(kick_thickness_mm / 2, kick_height_mm / 2, 0), bd.Vector(-kick_thickness_mm / 2, kick_height_mm / 2, 0)],
            close=True))
        parts["kick_plate"] = Solid(_sweep(prof, wire), ROLES["kick_plate"])

    # Collision: one solid box per straight run, from the path to the rail top, longer than the post gap.
    boxes: list[CollisionBox] = []
    thick = max(2 * rail_radius_mm, 2 * post_radius_mm, 60.0)
    for i in range(len(top_vs) - 1):
        a, b = top_vs[i], top_vs[i + 1]
        d = _unit(b - a)
        up = ups[i]
        across = _unit(np.cross(d, up))
        length = float(np.linalg.norm(b - a)) + thick          # overlap at each end so corners leave no gap
        floor_mid = (a + b) / 2 - up * centre_off
        centre = floor_mid + up * height_mm / 2
        boxes.append(CollisionBox(tuple(centre), (length, thick, height_mm), (tuple(d), tuple(across), tuple(up)), height_mm))

    return Handrail(parts, boxes, [tuple(p) for p in top_vs], [tuple(p) for p in post_bases], centre_off,
                    dict(height_mm=height_mm, post_pitch_mm=post_pitch_mm, intermediate_rails=intermediate_rails,
                         kick_plate=kick_plate, start=start, end=end, rail_radius_mm=rail_radius_mm))
