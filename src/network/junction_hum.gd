class_name JunctionHum
extends Node3D
## The ambient hum of a junction vault: a live junction hums softly, a dead one is silent. The gate is a pure
## function of the graph ([method should_hum]); the node starts or stops its player to match.

@export var junction_id: int = 0
## Node with `graph` and the `breaker_changed` / `line_spliced` signals. Unset: the network group's first node.
@export var system: Node
@export var volume_db: float = -24.0

var player: AudioStreamPlayer3D
var humming: bool = false


static func should_hum(graph: NetworkGraph, junction: int) -> bool:
	return graph != null and graph.junction_power(junction) > 0.0


func _ready() -> void:
	player = AudioStreamPlayer3D.new()
	player.stream = ProceduralSounds.engine_hum()
	player.unit_size = SubAudio.UNIT_SIZE
	player.volume_db = volume_db
	player.bus = AudioBuses.INSIDE
	add_child(player)
	var s: Node = _system()
	if s != null:
		for sig: StringName in [&"breaker_changed", &"line_spliced"]:
			if s.has_signal(sig):
				s.connect(sig, _on_changed)
	refresh()


func _system() -> Node:
	if system == null and is_inside_tree():
		system = get_tree().get_first_node_in_group(NetworkSystem.GROUP)
	return system


func _on_changed(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void:
	refresh()


func refresh() -> void:
	var s: Node = _system()
	set_humming(should_hum(null if s == null else s.get(&"graph") as NetworkGraph, junction_id))


func set_humming(value: bool) -> void:
	humming = value
	if player == null:
		return
	if value and not player.playing:
		player.play()
	elif not value and player.playing:
		player.stop()
