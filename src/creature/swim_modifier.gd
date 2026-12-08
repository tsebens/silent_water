@tool
class_name SwimModifier
extends SkeletonModifier3D
## Swims a fish by yawing its spine and fin bones, one pose update per frame, no physics.
## Add as a child of the Skeleton3D, or call `SwimModifier.attach(fish_root, tuning)`.
## Bones are found by the names in `tuning`, never by index.

@export var tuning: SwimTuning
## 0 to 1: raises frequency and amplitude. At 0 only an idle sway remains.
var speed: float = 0.0
## -1 to 1: bends the spine to one side or the other.
var turn: float = 0.0
## Amplitude multiplier for the pectoral flap. -1 (default) is automatic: harder when turning or slow.
## 0 holds the pectorals still; 1 is the base `pectoral_deg`.
var pectoral_drive: float = -1.0
## False holds the spine and tail at rest (a hover); fins keep only their flutter.
var body_wave_enabled: bool = true
## Body wave frequency (Hz) set directly; negative (default) derives it from `speed`.
var frequency_override: float = -1.0
## True once `setup()` found every bone.
var ready_ok: bool = false

var _phase: float = 0.0
var _flap: float = 0.0
var _flutter: float = 0.0
var _body: Array[int] = []
var _fins: Array[int] = []        ## dorsal, pectorals, pelvics, in that order
var _fin_kind: Array[int] = []    ## 0 dorsal, 1 pectoral, 2 pelvic
var _fin_sign: Array[float] = []
var _rest: Dictionary = {}        ## bone index -> Quaternion
var _last_usec: int = 0


## Make a modifier on the first Skeleton3D under `root`. Returns null (with push_error) on failure.
static func attach(root: Node, swim_tuning: SwimTuning = null) -> SwimModifier:
	var found: Array[Node] = root.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_error("SwimModifier: no Skeleton3D under %s" % root.name)
		return null
	var skel: Skeleton3D = found[0] as Skeleton3D
	var m: SwimModifier = SwimModifier.new()
	m.tuning = swim_tuning if swim_tuning != null else SwimTuning.new()
	skel.add_child(m)
	if not m.setup(skel):
		skel.remove_child(m)
		m.free()
		return null
	return m


func _ready() -> void:
	if not ready_ok:
		var skel: Skeleton3D = get_parent() as Skeleton3D
		if skel != null:
			setup(skel)


## Find every bone by name. A missing bone is an error (push_error) and returns false.
func setup(skel: Skeleton3D) -> bool:
	ready_ok = false
	if tuning == null:
		tuning = SwimTuning.new()
	_body.clear()
	_fins.clear()
	_fin_kind.clear()
	_fin_sign.clear()
	_rest.clear()
	var names: Array[String] = []
	for n: String in tuning.spine_bones:
		names.append(n)
	names.append(String(tuning.tail_bone))
	var missing: PackedStringArray = PackedStringArray()
	for n: String in names:
		var i: int = skel.find_bone(n)
		if i < 0:
			missing.append(n)
		_body.append(i)
	var groups: Array = [[tuning.dorsal_bones, 0], [tuning.pectoral_bones, 1], [tuning.pelvic_bones, 2]]
	for g: Array in groups:
		var k: int = 0
		for n: String in g[0] as PackedStringArray:
			var i: int = skel.find_bone(n)
			if i < 0:
				missing.append(n)
			_fins.append(i)
			_fin_kind.append(g[1] as int)
			_fin_sign.append(1.0 if k % 2 == 0 else -1.0)
			k += 1
	if not missing.is_empty():
		push_error("SwimModifier: skeleton has no bone named %s" % ", ".join(missing))
		_body.clear()
		_fins.clear()
		return false
	for i: int in _body + _fins:
		_rest[i] = skel.get_bone_rest(i).basis.get_rotation_quaternion()
	# Each instance starts at a random phase so a school does not swim in step.
	_phase = randf() * TAU
	_flap = randf() * TAU
	_flutter = randf() * TAU
	ready_ok = true
	return true


func set_speed(s: float) -> void:
	speed = clampf(s, 0.0, 1.0)


func set_turn(t: float) -> void:
	turn = clampf(t, -1.0, 1.0)


## Drive the wave at an exact frequency (Hz). Negative returns to the `speed` knob.
func set_frequency(hz: float) -> void:
	frequency_override = hz


func get_phase() -> float:
	return _phase


func set_phase(p: float) -> void:
	_phase = p


## Advance the wave clocks by `delta` seconds.
func advance(delta: float) -> void:
	var hz: float = frequency_override if frequency_override >= 0.0 else SwimWave.frequency(tuning, speed)
	_phase = fmod(_phase + TAU * hz * delta, TAU)
	_flap = fmod(_flap + TAU * tuning.pectoral_frequency * delta, TAU)
	_flutter = fmod(_flutter + TAU * tuning.flutter_frequency * delta, TAU)


## Write the pose for the current phase to the skeleton.
func pose() -> void:
	var skel: Skeleton3D = get_skeleton()
	if skel == null or not ready_ok:
		return
	for k: int in _body.size():
		_yaw(skel, _body[k], SwimWave.body_yaw(tuning, k, _phase, speed, turn) if body_wave_enabled else 0.0)
	var body_phase: float = _phase if body_wave_enabled else 0.0
	for k: int in _fins.size():
		var a: float
		match _fin_kind[k]:
			1:
				a = SwimWave.pectoral_yaw(tuning, _flap, speed, turn, pectoral_drive) * _fin_sign[k] \
					+ deg_to_rad(tuning.flutter_deg) * sin(_flutter)
			2:
				a = SwimWave.still_fin_yaw(tuning, _flutter + float(k), tuning.pelvic_deg, body_phase) * _fin_sign[k]
			_:
				a = SwimWave.still_fin_yaw(tuning, _flutter + float(k), tuning.dorsal_deg, body_phase)
		_yaw(skel, _fins[k], a)


func _yaw(skel: Skeleton3D, bone: int, angle: float) -> void:
	skel.set_bone_pose_rotation(bone, (_rest[bone] as Quaternion) * Quaternion(Vector3.UP, angle))


func _process_modification() -> void:
	var now: int = Time.get_ticks_usec()
	var delta: float = 0.0 if _last_usec == 0 else minf(float(now - _last_usec) / 1.0e6, 0.1)
	_last_usec = now
	advance(delta)
	pose()
