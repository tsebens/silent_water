class_name GroundCreatureGuard
extends RefCounted
## Keeps ground-walking creatures (hermit crabs, isopods) on the ground and out of the sub's hull (#1795).
##
## Holds the sub's current hull pose ([method set_hull], called each frame by [Game]) and answers whether a world
## point is inside the hull volume ([method SubLayout.inside_outer_hull]) padded by [member margin]. Inactive until a
## pose is set, so spawners built without a sub behave as before.

## Padding around the hull (m).
static var margin: float = 0.5
## Walk step used when ejecting a creature the hull has moved onto (m).
const EJECT_STEP: float = 0.25
const EJECT_MAX_STEPS: int = 400
## Distance used to sample the slope under a creature (m).
const SLOPE_SAMPLE: float = 0.25

static var _active: bool = false
static var _xf: Transform3D = Transform3D.IDENTITY
static var _inv: Transform3D = Transform3D.IDENTITY
static var _radius: float = 0.0


## The sub's hull pose in world space (the interior frame's transform).
static func set_hull(xf: Transform3D) -> void:
	_active = true
	_xf = xf
	_inv = xf.affine_inverse()
	_radius = SubLayout.hull_size().length() + margin * 2.0


## Forget the hull (tests, a rebuilt dive).
static func clear() -> void:
	_active = false


static func is_active() -> bool:
	return _active


## World position of the interior frame's origin; only meaningful while active.
static func hull_origin() -> Vector3:
	return _xf.origin


## True when the world point is inside the hull volume, padded by [member margin].
static func inside(world: Vector3) -> bool:
	if not _active:
		return false
	var l: Vector3 = _inv * world
	if (l - Vector3(0.0, SubLayout.hull_centre_y(), 0.0)).length() > _radius:
		return false
	if SubLayout.inside_outer_hull(l.x, l.y, l.z):
		return true
	for axis: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		var o: Vector3 = axis * margin
		if SubLayout.inside_outer_hull(l.x + o.x, l.y + o.y, l.z + o.z) or SubLayout.inside_outer_hull(l.x - o.x, l.y - o.y, l.z - o.z):
			return true
	return false


## Unit up-vector of the ground at world (x, z) from [param ground] (a Callable (x, z) -> y).
static func slope_normal(ground: Callable, x: float, z: float) -> Vector3:
	var s: float = SLOPE_SAMPLE
	var dx: float = float(ground.call(x + s, z)) - float(ground.call(x - s, z))
	var dz: float = float(ground.call(x, z + s)) - float(ground.call(x, z - s))
	return Vector3(-dx / (2.0 * s), 1.0, -dz / (2.0 * s)).normalized()


## Puts [param c] at [param base] + [param p] (the wander position, y ignored) seated on [param ground] and facing
## toward [param ahead]. With no valid [param ground] the creature stays on the plane. If the spot is inside the hull,
## the creature is held where it is, or, if it is itself inside the hull (the sub moved onto it), walked out.
## Returns false when the creature was held.
static func place(c: CrabWalker, base: Vector3, p: Vector3, ahead: Vector3, ground: Callable) -> bool:
	var has_ground: bool = ground.is_valid()
	var target: Vector3 = _seat(base, p, ground, has_ground)
	if inside(target):
		if not inside(base + c.position):
			return false
		target = _eject(target, ground, has_ground)
	var local: Vector3 = target - base
	var d: Vector3 = ahead - p
	d.y = 0.0
	var up: Vector3 = slope_normal(ground, target.x, target.z) if has_ground else Vector3.UP
	c.position = local
	if d.length_squared() > 0.000001:
		# Model front is +Z: face along the wander, lean to the slope.
		var z: Vector3 = (d - up * d.dot(up)).normalized()
		c.basis = Basis(up.cross(z), up, z)
	return true


static func _seat(base: Vector3, p: Vector3, ground: Callable, has_ground: bool) -> Vector3:
	var w: Vector3 = base + Vector3(p.x, 0.0, p.z)
	w.y = float(ground.call(w.x, w.z)) if has_ground else base.y + p.y
	return w


static func _eject(from: Vector3, ground: Callable, has_ground: bool) -> Vector3:
	var dir: Vector3 = Vector3(from.x - _xf.origin.x, 0.0, from.z - _xf.origin.z)
	if dir.length_squared() < 0.000001:
		dir = _xf.basis.x
		dir.y = 0.0
	dir = dir.normalized()
	var w: Vector3 = from
	for _i: int in range(EJECT_MAX_STEPS):
		if not inside(w):
			break
		w.x += dir.x * EJECT_STEP
		w.z += dir.z * EJECT_STEP
		if has_ground:
			w.y = float(ground.call(w.x, w.z))
	return w
