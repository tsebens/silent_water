class_name SeaAnemoneSwayer
extends Node3D
## The generated sea anemone with a procedural sway: a wave round the crown and out from the inner rings, a `current`
## that leans column and crown downstream, and a `withdraw()` trigger that pulls the crown in. One pose per frame, no
## physics. Bones are found by the names in `tuning`, never by index. Motion maths is in AnemoneSwayModel.

@export var tuning: AnemoneSwayTuning = preload("res://src/creature/anemone_sway_tuning.tres")

## True once `setup()` found every bone.
var ready_ok: bool = false

var _rig: AnemoneSway = AnemoneSway.new()
var _clock: float = 0.0
var _current_dir: Vector3 = Vector3.ZERO     ## this node's space
var _current_strength: float = 0.0
var _since_withdraw: float = -1.0            ## seconds since the trigger; negative when idle
var _to_skel: Basis = Basis.IDENTITY


func _ready() -> void:
	var found: Array[Node] = find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_error("SeaAnemoneSwayer: no Skeleton3D under %s" % name)
		return
	setup(found[0] as Skeleton3D)


## Find every bone by name. A missing bone is an error (push_error) and returns false.
func setup(skel: Skeleton3D) -> bool:
	if tuning == null:
		tuning = AnemoneSwayTuning.new()
	var to_self: Basis = (global_transform.affine_inverse() * skel.global_transform).basis
	_to_skel = to_self.inverse()
	ready_ok = _rig.setup(skel, tuning, _to_skel)
	# Each instance starts at a random phase so two anemones do not sway in step.
	_clock = randf() * TAU
	return ready_ok


## The current: a direction in this node's space (only its horizontal part counts) and a strength 0..1.
func set_current(direction: Vector3, strength: float) -> void:
	_current_dir = direction
	_current_strength = clampf(strength, 0.0, 1.0)


func get_clock() -> float:
	return _clock


func set_clock(c: float) -> void:
	_clock = c


## Pull the crown in and shorten the column; it relaxes back over a few seconds.
func withdraw() -> void:
	_since_withdraw = 0.0


## 0..1: how far withdrawn now.
func withdraw_amount() -> float:
	return AnemoneSwayModel.withdraw_amount(tuning, _since_withdraw)


func _process(delta: float) -> void:
	if not ready_ok:
		return
	advance(minf(delta, 0.1))
	pose()


## Advance the clocks by `delta` seconds.
func advance(delta: float) -> void:
	_clock = fmod(_clock + TAU * tuning.sway_frequency * delta, TAU)
	if _since_withdraw >= 0.0:
		_since_withdraw += delta
		if _since_withdraw > AnemoneSwayModel.withdraw_duration(tuning):
			_since_withdraw = -1.0


## Write the pose for the current state to the skeleton.
func pose() -> void:
	if not ready_ok:
		return
	_rig.pose(_clock, _to_skel * _current_dir, _current_strength, withdraw_amount())
