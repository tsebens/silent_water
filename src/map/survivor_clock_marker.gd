class_name SurvivorClockMarker
extends Node3D
## Draws each endangered survivor's clock beside their marker on a [HoloMap]: the digital
## countdown and a two-bar gauge (green: conscious time left, red: unconscious time
## left), from a [SurvivorClock] fed by the survivor's [BreathingNode]. Survivors who are
## aboard, dead, or in good air (an infinite estimate) get none. Close clocks are pushed
## side by side by [SurvivorClockLayout].

## Clock panel size and its offset from the marker, in display metres.
const PANEL_SIZE: Vector2 = Vector2(0.07, 0.03)
const OFFSET: Vector2 = Vector2(0.05, 0.0)
## Height of the panel above the marker.
const LIFT: float = 0.03
const BAR_HEIGHT: float = 0.005
const BAR_MARGIN: float = 0.004
const TEXT_PIXEL_SIZE: float = 0.0004

var _clocks: Dictionary = {}  # survivor instance id -> SurvivorClock
var _panels: Dictionary = {}  # survivor instance id -> Node3D
var _centers: Dictionary = {}  # survivor instance id -> Vector3 (display-local, laid out)


## Whether [param s] is shown a clock at all: not aboard, not dead.
static func shows(s: Node) -> bool:
	if s == null or not s.has_method(&"is_alive"):
		return false
	return not bool(s.get(&"aboard")) and bool(s.call(&"is_alive"))


## Refreshes every clock. [param survivors] are the nodes of the `survivors` group;
## [param to_display] maps a world point to display-local space.
func update(survivors: Array[Node], to_display: Callable) -> void:
	var ids: Array[int] = []
	var centers: Array[Vector2] = []
	var heights: Array[float] = []
	for s: Node in survivors:
		if not shows(s):
			continue
		var b: BreathingNode = s.get_node_or_null(^"Breathing") as BreathingNode
		if b == null:
			continue
		var id: int = s.get_instance_id()
		var clock: SurvivorClock = _clocks.get(id) as SurvivorClock
		if clock == null:
			clock = SurvivorClock.new()
			_clocks[id] = clock
		clock.update_from(b)
		if not clock.has_clock():
			continue
		var here: Vector3 = to_display.call((s as Node3D).global_position if (s as Node3D).is_inside_tree() else (s as Node3D).position) as Vector3
		ids.append(id)
		centers.append(Vector2(here.x, here.z) + OFFSET)
		heights.append(here.y + LIFT)
	var sizes: Array[Vector2] = []
	sizes.resize(ids.size())
	sizes.fill(PANEL_SIZE)
	var laid: Array[Vector2] = SurvivorClockLayout.layout(centers, sizes)
	_centers.clear()
	for k: int in ids.size():
		_centers[ids[k]] = Vector3(laid[k].x, heights[k], laid[k].y)
	for id: int in _panels.keys():
		if not _centers.has(id):
			(_panels[id] as Node).queue_free()
			_panels.erase(id)
	for id: int in _clocks.keys():
		if not _centers.has(id) and not _is_tracked(survivors, id):
			_clocks.erase(id)
	for id: int in ids:
		var panel: Node3D = _panels.get(id) as Node3D
		if panel == null:
			panel = _build_panel()
			_panels[id] = panel
			add_child(panel)
		panel.position = _centers[id] as Vector3
		_paint(panel, _clocks[id] as SurvivorClock)


## Number of clocks currently drawn.
func clock_count() -> int:
	return _centers.size()


## The clock drawn for [param survivor], or null when it has none.
func clock_for(survivor: Node) -> SurvivorClock:
	var id: int = survivor.get_instance_id()
	return _clocks.get(id) as SurvivorClock if _centers.has(id) else null


## Laid-out display-local centre of [param survivor]'s clock; [constant Vector3.INF] if none.
func clock_center(survivor: Node) -> Vector3:
	return _centers.get(survivor.get_instance_id(), Vector3.INF) as Vector3


static func _is_tracked(survivors: Array[Node], id: int) -> bool:
	for s: Node in survivors:
		if is_instance_valid(s) and s.get_instance_id() == id:
			return true
	return false


func _build_panel() -> Node3D:
	var panel: Node3D = Node3D.new()
	var label: Label3D = Label3D.new()
	label.name = "Text"
	label.pixel_size = TEXT_PIXEL_SIZE
	label.font_size = 48
	label.shaded = false
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = HoloMap.readout_color()
	label.position = Vector3(0.0, BAR_HEIGHT, 0.0)
	panel.add_child(label)
	for bar_name: String in ["Conscious", "Unconscious"]:
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = bar_name
		var q: QuadMesh = QuadMesh.new()
		q.size = Vector2(1.0, 1.0)
		mi.mesh = q
		mi.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.no_depth_test = true
		mi.material_override = mat
		panel.add_child(mi)
	return panel


func _paint(panel: Node3D, clock: SurvivorClock) -> void:
	(panel.get_node(^"Text") as Label3D).text = clock.text()
	var full: float = PANEL_SIZE.x - BAR_MARGIN * 2.0
	var rows: Array = [["Conscious", clock.conscious_fraction(), clock.conscious_color(), 0.0],
			["Unconscious", clock.unconscious_fraction(), clock.unconscious_color(), BAR_HEIGHT + BAR_MARGIN]]
	for r: Array in rows:
		var mi: MeshInstance3D = panel.get_node(NodePath(r[0] as String)) as MeshInstance3D
		var w: float = maxf(full * float(r[1]), 0.0001)
		mi.scale = Vector3(w, BAR_HEIGHT, 1.0)
		# Bars grow from the panel's left edge.
		mi.position = Vector3(-full * 0.5 + w * 0.5, -BAR_HEIGHT - float(r[3]), 0.0)
		(mi.material_override as StandardMaterial3D).albedo_color = r[2] as Color
