@tool
class_name TerrainLabFlyCamera
extends RefCounted
## The map view's fly camera as plain state: a position, a yaw and a pitch. Movement and look take injected input
## (a move vector, a mouse delta, the fast modifier), and do nothing unless the look button (right mouse) is held.
## Also the default-view maths: above the map on the line from its centre through a corner, looking at the centre.

const SPEED: float = 60.0
const FAST_FACTOR: float = 4.0
const LOOK_SENSITIVITY: float = 0.004
const MAX_PITCH: float = deg_to_rad(89.0)
## Default view elevation above the horizontal, in degrees.
const DEFAULT_ELEVATION_DEG: float = 40.0

var position: Vector3 = Vector3.ZERO
## Rotation about +y; 0 looks down -z, as a Camera3D does.
var yaw: float = 0.0
## Rotation about the camera's x; negative looks down.
var pitch: float = 0.0
var look_held: bool = false


func set_look_held(held: bool) -> void:
	look_held = held


func basis() -> Basis:
	return Basis.from_euler(Vector3(pitch, yaw, 0.0), EULER_ORDER_YXZ)


func transform() -> Transform3D:
	return Transform3D(basis(), position)


## Mouse look. `delta` is the mouse motion in pixels.
func look(delta: Vector2) -> void:
	if not look_held:
		return
	yaw -= delta.x * LOOK_SENSITIVITY
	pitch = clampf(pitch - delta.y * LOOK_SENSITIVITY, -MAX_PITCH, MAX_PITCH)


## Movement over `dt` seconds. `move` is (right, up, forward) in -1..1; up is world up.
func step(dt: float, move: Vector3, fast: bool) -> void:
	if not look_held or move == Vector3.ZERO:
		return
	var b: Basis = basis()
	var dir: Vector3 = b.x * move.x + Vector3.UP * move.y + (-b.z) * move.z
	var speed: float = SPEED * (FAST_FACTOR if fast else 1.0)
	position += dir.normalized() * speed * dt


func look_at_point(from: Vector3, target: Vector3) -> void:
	position = from
	var d: Vector3 = (target - from).normalized()
	yaw = atan2(-d.x, -d.z)
	pitch = asin(clampf(d.y, -1.0, 1.0))


## Puts the camera in the default view of a map `width_m` by `length_m`, heights between `y_min` and `y_max`.
## `fov_deg` is the vertical field of view and `aspect` width over height.
func snap_default(width_m: float, length_m: float, y_min: float, y_max: float, fov_deg: float, aspect: float) -> void:
	var v: Dictionary = default_view(width_m, length_m, y_min, y_max, fov_deg, aspect)
	look_at_point(v["position"] as Vector3, v["target"] as Vector3)


## {position, target}: the camera sits on the line from the map centre through the (+x, +z) corner, raised at the
## default elevation, as near as keeps all eight corners of the map's box inside the frustum.
static func default_view(width_m: float, length_m: float, y_min: float, y_max: float, fov_deg: float, aspect: float) -> Dictionary:
	var target: Vector3 = Vector3(0.0, (y_min + y_max) * 0.5, 0.0)
	var horizontal: Vector3 = Vector3(width_m, 0.0, length_m).normalized()
	var el: float = deg_to_rad(DEFAULT_ELEVATION_DEG)
	var dir: Vector3 = horizontal * cos(el) + Vector3.UP * sin(el)
	var dist: float = maxf(maxf(width_m, length_m), 1.0) * 0.25
	var limit: float = maxf(maxf(width_m, length_m), 1.0) * 100.0
	while dist < limit and not box_fits(target + dir * dist, target, width_m, length_m, y_min, y_max, fov_deg, aspect):
		dist *= 1.03
	return {"position": target + dir * dist, "target": target}


static func box_fits(from: Vector3, target: Vector3, width_m: float, length_m: float, y_min: float, y_max: float,
		fov_deg: float, aspect: float) -> bool:
	var cam: Transform3D = Transform3D(Basis.looking_at(target - from, Vector3.UP), from).affine_inverse()
	var ty: float = tan(deg_to_rad(fov_deg) * 0.5)
	var tx: float = ty * aspect
	for sx: float in [-0.5, 0.5]:
		for sz: float in [-0.5, 0.5]:
			for y: float in [y_min, y_max]:
				var p: Vector3 = cam * Vector3(sx * width_m, y, sz * length_m)
				if p.z >= -0.01 or absf(p.x) > -p.z * tx or absf(p.y) > -p.z * ty:
					return false
	return true
