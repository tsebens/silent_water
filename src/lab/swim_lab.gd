class_name SwimLab
extends Node3D
## Lab scene: three herring swim at three speeds (lazy, cruising, fleeing) while `turn` sweeps from side to side.
## Each instance starts at its own random phase. `tests/swim_capture.gd` renders review frames from it.

const SPEEDS: Array[float] = [0.15, 0.5, 1.0]
const SPACING: float = 0.4
const TURN_PERIOD: float = 8.0

@export var sweep_turn: bool = true

var swimmers: Array[HerringSwimmer] = []
var _t: float = 0.0


func _ready() -> void:
	var scene: PackedScene = load("res://src/creature/herring_swimmer.tscn") as PackedScene
	for i: int in range(SPEEDS.size()):
		var s: HerringSwimmer = scene.instantiate() as HerringSwimmer
		s.position = Vector3((float(i) - 1.0) * SPACING, 0.0, 0.0)
		add_child(s)
		s.set_speed(SPEEDS[i])
		swimmers.append(s)


func _process(delta: float) -> void:
	if not sweep_turn:
		return
	_t += delta
	var turn: float = sin(TAU * _t / TURN_PERIOD)
	for s: HerringSwimmer in swimmers:
		s.set_turn(turn)
