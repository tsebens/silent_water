class_name DemoCameraModel
extends RefCounted
## Camera maths for asset demo scenes, as plain state driven by injected input. The camera orbits a focus point at a
## distance derived from a framing size, so small and large assets both fill the frame. Azimuth is the compass bearing
## of the camera from the focus, measured from +z towards +x; elevation is above the ground plane.

const DEFAULT_AZIMUTH_DEG: float = 45.0
const DEFAULT_ELEVATION_DEG: float = 35.0
const MIN_ELEVATION_DEG: float = 5.0
const MAX_ELEVATION_DEG: float = 89.0
const FOV_DEG: float = 50.0
## Fraction of the frame the framing box's bounding sphere is allowed to fill.
const FRAME_FILL: float = 0.9
const MOVE_SPEED_PER_FRAMING: float = 1.0
const FAST_FACTOR: float = 4.0
const ORBIT_SENSITIVITY: float = 0.4
const PAN_SENSITIVITY: float = 0.0015
const ZOOM_STEP: float = 1.12
const MIN_DISTANCE_FACTOR: float = 0.2
const MAX_DISTANCE_FACTOR: float = 8.0

var focus: Vector3 = Vector3.ZERO
var azimuth_deg: float = DEFAULT_AZIMUTH_DEG
var elevation_deg: float = DEFAULT_ELEVATION_DEG
var distance: float = 1.0
var framing_size: float = 1.0
var aspect: float = 16.0 / 9.0
var orthographic: bool = false

var _default_focus: Vector3 = Vector3.ZERO


func _init(size: float = 1.0, at: Vector3 = Vector3.ZERO) -> void:
	frame(size, at)


## Sets the focus and framing size (the edge of a cube that must fit) and resets the view.
func frame(size: float, at: Vector3 = Vector3.ZERO) -> void:
	framing_size = maxf(size, 0.001)
	_default_focus = at
	reset()


func reset() -> void:
	focus = _default_focus
	azimuth_deg = DEFAULT_AZIMUTH_DEG
	elevation_deg = DEFAULT_ELEVATION_DEG
	distance = fit_distance()


func set_aspect(value: float) -> void:
	aspect = maxf(value, 0.01)


## Distance at which the framing cube's bounding sphere fits the narrower field of view.
func fit_distance() -> float:
	var half_v: float = deg_to_rad(FOV_DEG) * 0.5
	var half_h: float = atan(tan(half_v) * aspect)
	var radius: float = framing_size * sqrt(3.0) * 0.5
	return radius / (FRAME_FILL * sin(minf(half_v, half_h)))


func min_distance() -> float:
	return framing_size * MIN_DISTANCE_FACTOR


func max_distance() -> float:
	return framing_size * MAX_DISTANCE_FACTOR


## Unit vector from the focus to the camera.
func offset_direction() -> Vector3:
	var az: float = deg_to_rad(azimuth_deg)
	var el: float = deg_to_rad(elevation_deg)
	return Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el))


func position() -> Vector3:
	return focus + offset_direction() * distance


func transform() -> Transform3D:
	return Transform3D(Basis.looking_at(-offset_direction(), Vector3.UP), position())


## Vertical extent of the orthographic view, equal to what the perspective view shows at the focus.
func ortho_size() -> float:
	return 2.0 * distance * tan(deg_to_rad(FOV_DEG) * 0.5)


## Moves the focus. `move` is (right, up, forward) in -1..1, forward and right taken along the ground relative to the
## camera heading.
func step(dt: float, move: Vector3, fast: bool) -> void:
	if move == Vector3.ZERO:
		return
	var az: float = deg_to_rad(azimuth_deg)
	var forward: Vector3 = Vector3(-sin(az), 0.0, -cos(az))
	var right: Vector3 = Vector3(cos(az), 0.0, -sin(az))
	var dir: Vector3 = right * move.x + Vector3.UP * move.y + forward * move.z
	var speed: float = framing_size * MOVE_SPEED_PER_FRAMING * (FAST_FACTOR if fast else 1.0)
	focus += dir.normalized() * speed * dt


## Orbits about the focus. `delta` is the mouse motion in pixels; the distance is kept.
func orbit(delta: Vector2) -> void:
	azimuth_deg = fposmod(azimuth_deg - delta.x * ORBIT_SENSITIVITY, 360.0)
	elevation_deg = clampf(elevation_deg + delta.y * ORBIT_SENSITIVITY, MIN_ELEVATION_DEG, MAX_ELEVATION_DEG)


## Pans camera and focus together across the view plane. `delta` is the mouse motion in pixels.
func pan(delta: Vector2) -> void:
	var b: Basis = transform().basis
	focus += (-b.x * delta.x + b.y * delta.y) * distance * PAN_SENSITIVITY


## Zooms by wheel steps (positive zooms in), within the distance limits.
func zoom(steps: float) -> void:
	distance = clampf(distance / pow(ZOOM_STEP, steps), min_distance(), max_distance())


func toggle_projection() -> void:
	orthographic = not orthographic


## True when the point is inside the view frustum (perspective or orthographic).
func sees(point: Vector3) -> bool:
	var p: Vector3 = transform().affine_inverse() * point
	if p.z >= 0.0:
		return false
	var ty: float
	var tx: float
	if orthographic:
		var half: float = ortho_size() * 0.5
		return absf(p.y) <= half and absf(p.x) <= half * aspect
	ty = tan(deg_to_rad(FOV_DEG) * 0.5)
	tx = ty * aspect
	return absf(p.x) <= -p.z * tx and absf(p.y) <= -p.z * ty
