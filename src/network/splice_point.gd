class_name SplicePoint
extends Interactable
## The break in a line. While the line is broken it sparks and crackles (found by eye and ear); a
## diver holds interact to splice it. The hold lasts the dead or live splice time (live is faster),
## then asks the host through [NetworkSystem.request_splice]. The host decides the outcome.
## The value of this Interactable is hold progress (0..1), so others see someone working on it.

signal spliced(point: SplicePoint)

## Spark crackle, linear intensity (about 70 dB).
const CRACKLE_INTENSITY: float = 1e-3

@export var line_id: int = 0
## Node with `splice_is_broken`, `splice_seconds` and `request_splice`. Unset: the network group's first node.
@export var system: Node
@export var sparks: CPUParticles3D
@export var grab_shape: CollisionShape3D

var is_broken: bool = false

var _held_time: float = 0.0
var _crackle: AudioStreamPlayer3D


func _init() -> void:
	super._init()
	min_value = 0.0
	max_value = 1.0


func _ready() -> void:
	super._ready()
	_crackle = AudioStreamPlayer3D.new()
	_crackle.stream = ProceduralSounds.crackle()
	_crackle.unit_size = SubAudio.UNIT_SIZE
	_crackle.bus = AudioBuses.INSIDE
	add_child(_crackle)
	var s: Node = _system()
	if s != null and s.has_signal(&"line_spliced"):
		s.connect(&"line_spliced", _on_line_spliced)
	refresh()


func _system() -> Node:
	if system == null and is_inside_tree():
		system = get_tree().get_first_node_in_group(NetworkSystem.GROUP)
	return system


func _on_line_spliced(spliced_line: int, _peer: int, _live: bool) -> void:
	if spliced_line == line_id:
		refresh()


## Re-read whether the line is still broken.
func refresh() -> void:
	var s: Node = _system()
	set_broken(s != null and bool(s.call(&"splice_is_broken", line_id)))


func set_broken(broken: bool) -> void:
	is_broken = broken
	if sparks != null:
		sparks.emitting = broken
	if grab_shape != null:
		grab_shape.disabled = not broken
	if _crackle != null:
		if broken:
			_crackle.volume_db = SubAudio.volume_for(CRACKLE_INTENSITY)
			if is_inside_tree():
				_crackle.play(randf())
		else:
			_crackle.stop()
	if not broken and is_held_locally():
		end_interaction()


## Seconds this hold needs right now: shorter while the line is live.
func required_seconds() -> float:
	var s: Node = _system()
	return float(s.call(&"splice_seconds", line_id)) if s != null else 8.0


func begin_interaction() -> void:
	if not is_broken:
		return
	_held_time = 0.0
	super.begin_interaction()


## Mouse movement does nothing: splicing is a plain hold.
func drag(_relative: Vector2) -> void:
	pass


func end_interaction() -> void:
	if is_held_locally() and get_value() < 1.0:
		drive_to(0.0)  # Let go early: the splice starts over.
	super.end_interaction()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not is_held_locally() or not is_broken:
		return
	var needed: float = required_seconds()
	_held_time += delta
	drive_to(minf(_held_time / needed, 1.0))
	if _held_time >= needed:
		end_interaction()
		complete_splice()


## The holder finished: ask the host to make the line whole.
func complete_splice() -> void:
	var s: Node = _system()
	if s != null:
		s.call(&"request_splice", line_id)
	spliced.emit(self)


func noise_intensity() -> float:
	return 0.0


func interaction_hint() -> String:
	return "hold interact to splice the line"
