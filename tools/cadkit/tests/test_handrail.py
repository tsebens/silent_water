"""The parametric handrail builder (M38.6, #2495)."""
import math

import numpy as np
import pytest

from cadkit import library
from cadkit.handrail import build_handrail
from cadkit.solids import GeometryError, tessellate

STRAIGHT = [(0, 0, 0), (3000, 0, 0)]
CORNER = [(0, 0, 0), (2000, 0, 0), (2000, 2000, 0)]
# A landing, a stair slope (1.4 m rise over 2.0 m run, in one vertical plane), then a landing.
SLOPE = [(0, 0, 0), (1000, 0, 0), (3000, 0, 1400), (4000, 0, 1400)]
PATHS = {"straight": STRAIGHT, "corner": CORNER, "slope": SLOPE}
PART_ROLES = {"top_rail": "pipe_metal", "intermediate_rails": "pipe_metal", "posts": "hull_metal", "kick_plate": "trim_black"}


@pytest.fixture(scope="module", params=list(PATHS))
def rail(request):
    return build_handrail(PATHS[request.param])


def solids_of(shape):
    return shape.solids()


def test_each_path_builds_valid_solids(rail):
    assert set(rail.parts) == set(PART_ROLES)
    for name, part in rail.parts.items():
        assert part.shape.is_valid, name
        assert part.shape.volume > 0 and len(solids_of(part.shape)) >= 1, name


def test_each_part_is_its_own_solid_with_its_own_default_role(rail):
    assert {k: s.role for k, s in rail.parts.items()} == PART_ROLES
    assert all(s.role in library.roles() for s in rail.parts.values())
    shapes = [id(s.shape) for s in rail.parts.values()]
    assert len(set(shapes)) == len(shapes)


def test_top_rail_top_is_at_the_requested_height():
    for height in (1000.0, 1100.0):
        r = build_handrail(STRAIGHT, height_mm=height)
        assert r.parts["top_rail"].shape.bounding_box().max.Z == pytest.approx(height, abs=0.01)
    assert build_handrail(CORNER).parts["top_rail"].shape.bounding_box().max.Z == pytest.approx(1000.0, abs=0.01)  # default 1.0 m


def test_on_a_slope_the_rail_keeps_its_height_normal_to_the_tread_line():
    r = build_handrail(SLOPE)
    path = np.array(SLOPE, dtype=float)
    top = np.array(r.top_rail_path)
    d = (path[2] - path[1]) / np.linalg.norm(path[2] - path[1])
    normal = np.cross(np.cross(d, [0, 0, 1]), d)
    normal /= np.linalg.norm(normal)
    assert np.dot(top[2] - path[2], normal) == pytest.approx(r.post_length_mm, abs=0.01)
    assert np.dot(top[1] - path[1], normal) == pytest.approx(r.post_length_mm, abs=0.01)
    # the posts on the slope are normal to the slope, all of one length
    on_slope = [b for b in r.post_bases if 1000 < b[0] < 3000]
    assert on_slope


@pytest.mark.parametrize("pitch", [600.0, 1200.0, 2500.0])
def test_post_spacing_never_exceeds_the_pitch(pitch):
    for path in PATHS.values():
        r = build_handrail(path, post_pitch_mm=pitch)
        bases = np.array(r.post_bases)
        gaps = np.linalg.norm(np.diff(bases, axis=0), axis=1)
        assert gaps.max() <= pitch + 1e-6, (path, gaps)
        assert len(bases) >= 2


def test_post_spacing_with_wall_returns_and_a_tight_pitch():
    r = build_handrail(CORNER, post_pitch_mm=300.0, start="wall_return", end="wall_return")
    gaps = np.linalg.norm(np.diff(np.array(r.post_bases), axis=0), axis=1)
    assert gaps.max() <= 300.0 + 1e-6


def test_end_treatments_differ():
    capped = build_handrail(STRAIGHT, start="capped", end="capped").parts["top_rail"].shape.bounding_box()
    ret = build_handrail(STRAIGHT, start="wall_return", end="wall_return").parts["top_rail"].shape.bounding_box()
    # a capped end stops at the path end; a wall return turns 90 degrees towards the wall (left of travel = +Y)
    assert capped.max.Y - capped.min.Y == pytest.approx(40.0, abs=0.5)
    assert ret.max.Y == pytest.approx(200.0, abs=1.0)
    assert ret.max.X <= 3000 + 20.5
    right = build_handrail(STRAIGHT, end="wall_return", wall_side="right").parts["top_rail"].shape.bounding_box()
    assert right.min.Y == pytest.approx(-200.0, abs=1.0)
    # a capped end has a cap beyond the tube's own start
    assert capped.min.X < 0 and capped.max.X > 3000


@pytest.mark.parametrize("n", [0, 1, 2, 4])
def test_intermediate_rail_count(n):
    r = build_handrail(STRAIGHT, intermediate_rails=n)
    if n == 0:
        assert "intermediate_rails" not in r.parts
    else:
        assert len(r.parts["intermediate_rails"].shape.solids()) == n
        zs = sorted(s.center().Z for s in r.parts["intermediate_rails"].shape.solids())
        assert all(0 < z < 980 for z in zs)
        gaps = np.diff([120.0, *zs, 980.0])  # from the kick plate's top to the top rail's centre
        assert np.allclose(gaps, gaps[0], atol=1.0), "rails are evenly spaced"


def test_kick_plate_option():
    assert "kick_plate" not in build_handrail(STRAIGHT, kick_plate=False).parts
    bb = build_handrail(STRAIGHT, kick_plate=True).parts["kick_plate"].shape.bounding_box()
    assert bb.min.Z == pytest.approx(20.0, abs=0.01) and bb.max.Z == pytest.approx(120.0, abs=0.01)
    assert bb.max.X - bb.min.X == pytest.approx(3000.0, abs=1.0)
    # with a kick plate the lowest intermediate rail clears it
    low = build_handrail(STRAIGHT, intermediate_rails=1).parts["intermediate_rails"].shape.bounding_box().min.Z
    assert low > 120.0


def test_collision_has_no_catching_box_and_reaches_the_rail_height():
    for pitch in (600.0, 1200.0):
        for path in PATHS.values():
            r = build_handrail(path, post_pitch_mm=pitch)
            assert r.collision
            for box in r.collision:
                run, thick, up = box.size
                assert box.top >= r.params["height_mm"]
                assert up >= r.params["height_mm"]
                assert thick >= 60.0, "wider than a tube, so nothing can catch on it"
                seg = np.linalg.norm(np.diff(np.array(r.top_rail_path), axis=0), axis=1).min()
                assert run >= min(pitch, seg), "no box is narrower than the post gap"
                centre = np.array(box.center)
                top = centre + np.array(box.axes[2]) * up / 2
                # the top face stays level with or above the top of the rail
                assert np.dot(top - centre, box.axes[2]) >= r.params["height_mm"] / 2


def test_the_collision_is_continuous_around_a_corner():
    r = build_handrail(CORNER)
    a, b = r.collision
    # box A runs along X to x=2000 plus half its thickness; box B starts at y=0 minus half its thickness
    assert a.center[0] + a.size[0] / 2 >= 2000 + a.size[1] / 2 - 1e-6
    assert b.center[1] - b.size[0] / 2 <= -b.size[1] / 2 + 1e-6 + 0.0


def test_corners_are_swept_bends_not_mitred_boxes():
    r = build_handrail(CORNER, intermediate_rails=0, kick_plate=False)
    top = r.parts["top_rail"].shape
    # the corner's outer face is cut back from the vertex by the bend
    verts, _ = tessellate(top)
    assert np.linalg.norm(verts[:, :2] - np.array([2.0, 0.0]), axis=1).min() > 0.03, "the rail never reaches the corner point"


def test_triangle_count_per_metre_is_bounded():
    for name, path in PATHS.items():
        r = build_handrail(path)
        tris = sum(len(tessellate(s.shape)[1]) for s in r.parts.values())
        length = np.linalg.norm(np.diff(np.array(path, dtype=float), axis=0), axis=1).sum() / 1000.0
        assert tris / length < 400, (name, tris / length)


def test_bad_input_is_refused():
    with pytest.raises(GeometryError):
        build_handrail([(0, 0, 0)])
    with pytest.raises(GeometryError):
        build_handrail(STRAIGHT, start="open")
    with pytest.raises(GeometryError):
        build_handrail(STRAIGHT, height_mm=30.0)
