class_name BreakerBay
extends Interactable
## Greybox breaker bay for one outgoing line: a status lamp plus a switch (click) and a reset
## (click while tripped, or a replace while blown). The bay holds no state of its own; it reads
## [NetworkSystem] and sends `request_*` calls.

const B := NetworkSystem.BreakerState

@export var line_id: int = 0
## Node with `breaker_state`, `request_switch`, `request_reset`, `request_replace`.
## Unset: the first node in the network group.
@export var system: Node
@export var lamp: MeshInstance3D
@export var lamp_energy: float = 2.0


func _ready() -> void:
	super._ready()
	refresh()


func _process(_delta: float) -> void:
	refresh()


func _system() -> Node:
	if system == null and is_inside_tree():
		system = get_tree().get_first_node_in_group(NetworkSystem.GROUP)
	return system


func current_state() -> int:
	var s: Node = _system()
	if s == null:
		return B.OFF
	return int(s.call(&"breaker_state", line_id))


static func lamp_swatch(state: int) -> StringName:
	match state:
		B.ON:
			return &"light_ok"
		B.TRIPPED:
			return &"light_warn"
		B.BLOWN:
			return &"light_alarm"
	return &""


func refresh() -> void:
	if lamp == null:
		return
	var swatch: StringName = lamp_swatch(current_state())
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	if swatch == &"":
		mat.emission_enabled = false
	else:
		var pal: Palette = Palette.main()
		var c: Color = pal.color(swatch) if pal != null else Color.WHITE
		mat.albedo_color = c
		mat.emission_enabled = true
		mat.emission = c
		mat.emission_energy_multiplier = lamp_energy
	lamp.material_override = mat


## A click: the request the state calls for.
func begin_interaction() -> void:
	var s: Node = _system()
	if s == null:
		return
	match current_state():
		B.ON:
			s.call(&"request_switch", line_id, false)
		B.OFF:
			s.call(&"request_switch", line_id, true)
		B.TRIPPED:
			s.call(&"request_reset", line_id)
		B.BLOWN:
			s.call(&"request_replace", line_id)


func drag(_relative: Vector2) -> void:
	pass


func end_interaction() -> void:
	pass


func noise_intensity() -> float:
	return 0.0


func interaction_hint() -> String:
	match current_state():
		B.TRIPPED:
			return "click to reset"
		B.BLOWN:
			return "click to replace"
	return "click to switch"
