@tool
class_name TerrainLabOrbitCamera
extends RefCounted
## The Terrain Lab's orbit camera as plain state: a pivot, a yaw, a pitch and a distance. Input is injected (mouse
## deltas, wheel steps, a hit point). Orbit turns the camera around the pivot, pan slides the pivot in the view plane,
## zoom moves the camera toward the pivot. Converts to and from the fly camera so swapping never moves the view.

const ORBIT_SENSITIVITY: float = 0.006
const ZOOM_FACTOR: float = 0.9
const MIN_DISTANCE: float = 1.0
const MAX_DISTANCE: float = 40000.0
const MAX_PITCH: float = deg_to_rad(89.0)

var pivot: Vector3 = Vector3.ZERO
## Rotation about +y; 0 looks down -z, as a Camera3D does.
var yaw: float = 0.0
## Rotation about the camera's x; negative looks down.
var pitch: float = 0.0
var distance: float = 100.0


func basis() -> Basis:
	return Basis.from_euler(Vector3(pitch, yaw, 0.0), EULER_ORDER_YXZ)


func position() -> Vector3:
	return pivot + basis().z * distance


func transform() -> Transform3D:
	return Transform3D(basis(), position())


## Turns the camera around the pivot. `delta` is the mouse motion in pixels.
func orbit(delta: Vector2) -> void:
	yaw -= delta.x * ORBIT_SENSITIVITY
	pitch = clampf(pitch - delta.y * ORBIT_SENSITIVITY, -MAX_PITCH, MAX_PITCH)


## Slides the pivot (and so the camera) in the view plane so the scene follows the cursor. `delta` is pixels,
## `fov_deg` the vertical field of view and `viewport_height` the viewport's height in pixels.
func pan(delta: Vector2, fov_deg: float, viewport_height: float) -> void:
	var per_pixel: float = 2.0 * distance * tan(deg_to_rad(fov_deg) * 0.5) / maxf(viewport_height, 1.0)
	var b: Basis = basis()
	pivot += (-b.x * delta.x + b.y * delta.y) * per_pixel


## Moves the camera toward the pivot for positive `steps` (wheel up), away for negative.
func zoom(steps: float) -> void:
	distance = clampf(distance * pow(ZOOM_FACTOR, steps), MIN_DISTANCE, MAX_DISTANCE)


## Puts the pivot on `point`: the camera stays where it is and turns to look at it.
func set_pivot(point: Vector3) -> void:
	var from: Vector3 = position()
	look_from(from, point)


## Places the camera at `from` looking at `target`, with the pivot on `target`.
func look_from(from: Vector3, target: Vector3) -> void:
	var d: Vector3 = target - from
	distance = clampf(d.length(), MIN_DISTANCE, MAX_DISTANCE)
	d = d.normalized()
	yaw = atan2(-d.x, -d.z)
	pitch = asin(clampf(d.y, -1.0, 1.0))
	pivot = from + d * distance


## Takes the fly camera's view, keeping the current distance for the pivot.
func adopt(fly: TerrainLabFlyCamera) -> void:
	yaw = fly.yaw
	pitch = fly.pitch
	pivot = fly.position - basis().z * distance


## Gives the fly camera this view.
func apply_to(fly: TerrainLabFlyCamera) -> void:
	fly.position = position()
	fly.yaw = yaw
	fly.pitch = pitch
