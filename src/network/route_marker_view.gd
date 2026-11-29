class_name RouteMarkerView
extends Node3D
## The route markers of one line: amber when the line is live, dim emergency red when dead. When the line becomes
## live they relight one at a time from the live end ([MarkerRelight]). Greybox stand-ins (small emissive
## spheres) until the network assets land. Reads [NetworkSystem]; holds no network state.

@export var line_id: int = 0
## Node with `graph` and the `breaker_changed` / `line_spliced` signals. Unset: the network group's first node.
@export var system: Node
@export var marker_radius: float = 0.08
@export var lamp_energy: float = 1.5

var relight: MarkerRelight = MarkerRelight.new()
var _marks: Array[MeshInstance3D] = []
var _live: bool = false
var _line: NetworkLine


static func marker_swatch(live: bool) -> StringName:
	return &"light_infra_amber" if live else &"light_infra_red"


func _ready() -> void:
	var s: Node = _system()
	if s == null:
		return
	for sig: StringName in [&"breaker_changed", &"line_spliced"]:
		if s.has_signal(sig):
			s.connect(sig, _on_changed)
	bind(s.get(&"graph") as NetworkGraph, s.get(&"tuning") as NetworkRuntimeTuning)


func _system() -> Node:
	if system == null and is_inside_tree():
		system = get_tree().get_first_node_in_group(NetworkSystem.GROUP)
	return system


## Build the markers of [param line] from the record and take the line's current state, lit or dark at once.
func bind(graph: NetworkGraph, tuning: NetworkRuntimeTuning, line: NetworkLine = null) -> void:
	if line == null and graph != null:
		line = graph.line(line_id)
	_line = line
	_graph = graph
	for m: MeshInstance3D in _marks:
		m.queue_free()
	_marks.clear()
	var n: int = 0 if line == null else line.markers.size()
	for i: int in n:
		var mi: MeshInstance3D = MeshInstance3D.new()
		var mesh: SphereMesh = SphereMesh.new()
		mesh.radius = marker_radius
		mesh.height = marker_radius * 2.0
		mi.mesh = mesh
		mi.position = line.markers[i]
		add_child(mi)
		_marks.append(mi)
	var rate: float = 4.0 if tuning == null else tuning.relight_markers_per_second
	relight = MarkerRelight.new(n, rate, true)
	_live = graph != null and graph.is_line_live(line_id)
	relight.set_all(_live)
	_paint_all()


var _graph: NetworkGraph


func _on_changed(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void:
	if _graph == null:
		return
	var now: bool = _graph.is_line_live(line_id)
	if now == _live:
		return
	_live = now
	if now:
		relight.start()
	else:
		relight.set_all(false)
	_paint_all()


func _process(delta: float) -> void:
	if relight.is_running():
		relight.advance(delta)
		_paint_all()


func _paint_all() -> void:
	for i: int in _marks.size():
		_paint(i, relight.is_lit(i))


## A dark-but-restoring marker shows the dead colour until its turn.
func _paint(i: int, lit: bool) -> void:
	var swatch: StringName = marker_swatch(lit)
	var pal: Palette = Palette.main()
	var c: Color = pal.color(swatch) if pal != null else Color.WHITE
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = c
	mat.emission_enabled = true
	mat.emission = c
	mat.emission_energy_multiplier = lamp_energy if lit else lamp_energy * 0.4
	_marks[i].material_override = mat


func marker_count() -> int:
	return _marks.size()
