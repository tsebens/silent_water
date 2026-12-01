class_name PilotHologram
extends Node3D
## Drives the pilot's hologram. Its on/off state and zoom belong to the station,
## not the pilot: on at start, and they stay as the last pilot left them.
## While the local player holds the pilot seat, Q toggles it and the wheel zooms
## between the map table hologram's min and max scale. The host is authoritative:
## requests go to it, it applies them and sends the state to every peer, and to
## a peer that joins later. When on, faint rays run from two emitter points to
## the hologram centre; when off, the display and the rays are hidden.

## Wheel step: scale change per notch.
const ZOOM_STEP: float = 1.15
## Palette light swatches of the two rays.
const RAY_SWATCHES: Array[StringName] = [&"light_readout", &"light_readout"]
const RAY_ALPHA: float = 0.12
const RAY_WIDTH: float = 0.004

@export var holo: HoloMap
@export var seat: PilotSeat
## The map table's hologram: its min and max scale bound the zoom.
@export var zoom_limits: HoloMap
## The two ray start points.
@export var emitters: Array[Node3D] = []

var is_on: bool = true
var _rays: Array[MeshInstance3D] = []

## The host sent the state to [param peer] (0: everyone). Fires offline too, for tests.
signal state_sent(peer: int, on: bool, mpu: float)


func _ready() -> void:
	_build_rays()
	_apply()
	Net.peer_joined.connect(_on_peer_joined)


func min_mpu() -> float:
	return zoom_limits.min_meters_per_unit if zoom_limits != null else holo.min_meters_per_unit


func max_mpu() -> float:
	return zoom_limits.max_meters_per_unit if zoom_limits != null else holo.max_meters_per_unit


func ray_meshes() -> Array[MeshInstance3D]:
	return _rays


## Local request: toggles, only while the local player is at the pilot seat.
func toggle() -> bool:
	if seat == null or not seat.is_held_locally():
		return false
	_request(not is_on, holo.meters_per_unit)
	return true


## Local request: one wheel notch, only while seated. Returns whether it was taken.
func zoom_wheel(up: bool) -> bool:
	if seat == null or not seat.is_held_locally() or holo == null:
		return false
	var mpu: float = holo.meters_per_unit / ZOOM_STEP if up else holo.meters_per_unit * ZOOM_STEP
	_request(is_on, mpu)
	return true


func _request(on: bool, mpu: float) -> void:
	mpu = clampf(mpu, min_mpu(), max_mpu())
	if multiplayer.is_server():
		host_set(on, mpu)
	elif Net.is_online():
		_rpc_request.rpc_id(1, on, mpu)


## Host: applies the state and sends it to everyone.
func host_set(on: bool, mpu: float) -> void:
	if not multiplayer.is_server():
		return
	apply_state(on, mpu)
	_send(0)


## Shows [param on] and [param mpu] on this peer.
func apply_state(on: bool, mpu: float) -> void:
	is_on = on
	if holo != null:
		holo.meters_per_unit = clampf(mpu, min_mpu(), max_mpu())
	_apply()


func _apply() -> void:
	if holo != null:
		holo.visible = is_on
	for r: MeshInstance3D in _rays:
		r.visible = is_on


func _send(peer: int) -> void:
	state_sent.emit(peer, is_on, holo.meters_per_unit)
	if not Net.is_online():
		return
	if peer == 0:
		_rpc_set.rpc(is_on, holo.meters_per_unit)
	else:
		_rpc_set.rpc_id(peer, is_on, holo.meters_per_unit)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request(on: bool, mpu: float) -> void:
	# Only the pilot is heard.
	if seat != null and seat.state.holder == multiplayer.get_remote_sender_id():
		host_set(on, mpu)


@rpc("authority", "call_remote", "reliable")
func _rpc_set(on: bool, mpu: float) -> void:
	apply_state(on, mpu)


func _on_peer_joined(peer_id: int) -> void:
	if multiplayer.is_server() and holo != null:
		_send(peer_id)


func _build_rays() -> void:
	for i: int in range(emitters.size()):
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "Ray%d" % i
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		var c: Color = Palette.main().color(RAY_SWATCHES[i % RAY_SWATCHES.size()])
		c.a = RAY_ALPHA
		mat.albedo_color = c
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_meta(&"swatch", RAY_SWATCHES[i % RAY_SWATCHES.size()])
		add_child(mi)
		_rays.append(mi)
	_update_ray_geometry()


func _process(_delta: float) -> void:
	if is_on:
		_update_ray_geometry()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pilot_hologram_toggle") and not event.is_echo():
		if toggle():
			get_viewport().set_input_as_handled()
		return
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb != null and mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		if zoom_wheel(mb.button_index == MOUSE_BUTTON_WHEEL_UP):
			get_viewport().set_input_as_handled()


## Each ray is a thin quad stretched from its emitter to the hologram centre.
func _update_ray_geometry() -> void:
	if holo == null or not holo.is_inside_tree() or not is_inside_tree():
		return
	var centre: Vector3 = holo.global_position
	for i: int in range(_rays.size()):
		var from: Vector3 = emitters[i].global_position
		var mesh: ImmediateMesh = _rays[i].mesh as ImmediateMesh
		if mesh == null:
			mesh = ImmediateMesh.new()
			_rays[i].mesh = mesh
		mesh.clear_surfaces()
		var a: Vector3 = _rays[i].to_local(from)
		var b: Vector3 = _rays[i].to_local(centre)
		var side: Vector3 = (b - a).cross(Vector3.UP)
		side = side.normalized() * RAY_WIDTH if side.length() > 1e-6 else Vector3.RIGHT * RAY_WIDTH
		mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		mesh.surface_add_vertex(a - side)
		mesh.surface_add_vertex(a + side)
		mesh.surface_add_vertex(b - side)
		mesh.surface_add_vertex(b + side)
		mesh.surface_end()
