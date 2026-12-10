class_name JunctionLamp
extends Node
## A facility's lamp that is lit while its junction has power and dark without (#2363): a power plant's stack band.
## Lit, the lamp shows its own role material (the look is Tristan's, docs/palette.md); dark, an unlit override in
## the `info_black` swatch. Follows the graph as [JunctionHum] does.

const DARK_SWATCH: StringName = &"info_black"

@export var junction_id: int = 0
## Node with `graph` and the `breaker_changed` / `line_spliced` signals. Unset: the network group's first node.
@export var system: Node
## The lamp's meshes: every [MeshInstance3D] under this node.
@export var lamp: Node3D

var lit: bool = true


## Whether the lamp of [param junction] is lit: the junction has power.
static func should_light(graph: NetworkGraph, junction: int) -> bool:
	return graph != null and graph.junction_power(junction) > 0.0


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


## Match the graph. With no network to read (a review scene), the lamp is left as built, lit.
func refresh() -> void:
	var s: Node = _system()
	var graph: NetworkGraph = null if s == null else s.get(&"graph") as NetworkGraph
	if graph != null:
		set_lit(should_light(graph, junction_id))


func set_lit(value: bool) -> void:
	lit = value
	if lamp == null:
		return
	var dark: StandardMaterial3D = null
	if not value:
		dark = StandardMaterial3D.new()
		var pal: Palette = Palette.main()
		dark.albedo_color = pal.color(DARK_SWATCH) if pal != null else Color.BLACK
	for mi: MeshInstance3D in meshes():
		mi.material_override = dark


## Every mesh of the lamp.
func meshes() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if lamp == null:
		return out
	var stack: Array[Node] = [lamp]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			out.append(n as MeshInstance3D)
		stack.append_array(n.get_children())
	return out
