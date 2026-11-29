class_name JunctionReadout
extends Node3D
## In-world display on a junction vault: power available and network health for the junction's subnetwork (no HUD).
## Greybox: a Label3D. The text is computed by [method text_for], a pure function of the graph.

enum Health { LIVE, DEGRADED, DEAD }

@export var junction_id: int = 0
## Node with `graph` and the `breaker_changed` / `line_spliced` signals. Unset: the network group's first node.
@export var system: Node
@export var label: Label3D


## Health of a junction's subnetwork: DEAD with no power; DEGRADED when powered but one of the lines at this
## junction is not carrying power (broken, or its breaker off, tripped or blown); otherwise LIVE.
static func health(graph: NetworkGraph, junction: int) -> Health:
	if graph == null or graph.junction_power(junction) <= 0.0:
		return Health.DEAD
	var lines: PackedInt32Array = graph.lines_at(junction)
	for id: int in lines:
		if not graph.is_line_live(id):
			return Health.DEGRADED
	return Health.LIVE


## (Lines at the junction carrying power, all lines at the junction). None carry power in a dead subnetwork.
static func line_counts(graph: NetworkGraph, junction: int) -> Vector2i:
	if graph == null:
		return Vector2i.ZERO
	var lines: PackedInt32Array = graph.lines_at(junction)
	var ok: int = 0
	if graph.junction_power(junction) <= 0.0:
		return Vector2i(0, lines.size())
	for id: int in lines:
		if graph.is_line_live(id):
			ok += 1
	return Vector2i(ok, lines.size())


static func text_for(graph: NetworkGraph, junction: int) -> String:
	var power: float = 0.0 if graph == null else graph.junction_power(junction)
	var c: Vector2i = line_counts(graph, junction)
	var word: String = ["OK", "DEGRADED", "DEAD"][health(graph, junction)]
	return "POWER %d A\nNET %s %d/%d" % [roundi(power), word, c.x, c.y]


## Palette swatch the readout text is drawn in.
static func swatch_for(h: Health) -> StringName:
	match h:
		Health.LIVE:
			return &"light_ok"
		Health.DEGRADED:
			return &"light_warn"
	return &"light_alarm"


func _ready() -> void:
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


func current_text() -> String:
	var s: Node = _system()
	return text_for(null if s == null else s.get(&"graph") as NetworkGraph, junction_id)


func refresh() -> void:
	if label == null:
		return
	var s: Node = _system()
	var g: NetworkGraph = null if s == null else s.get(&"graph") as NetworkGraph
	label.text = text_for(g, junction_id)
	var pal: Palette = Palette.main()
	if pal != null:
		label.modulate = pal.color(swatch_for(health(g, junction_id)))
