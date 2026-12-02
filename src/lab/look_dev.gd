class_name LookDev
extends Node3D
## Look-dev scene (hand-owned, not generated; #2079): every interior role on labelled sample shapes, a cockpit
## corner, a station and a seat from the real assets, and switchable cabin, stealth-red and work lights. Roles are
## shared materials, so a change in the Inspector (or to a swatch) shows up here live. Keys 1, 2, 3 or the
## drop-down switch the light.
## Samples are built from the role list at load, so a new interior role appears with no edit to this scene.

const PRESETS: Array[Dictionary] = [
	{"name": "Cabin", "swatch": &"light_cabin", "energy": 1.2},
	{"name": "Stealth red", "swatch": &"light_stealth_red", "energy": 1.2},
	{"name": "Work", "swatch": &"light_work_white", "energy": 2.2},
]
const COLUMNS: int = 8
const PITCH: Vector2 = Vector2(1.6, 1.3)
const REAL_ASSETS: Array[Dictionary] = [
	{"name": "CockpitCorner", "path": "res://assets/models/stations/pilot_station/pilot_station.tscn"},
	{"name": "Station", "path": "res://assets/models/stations/sonar_console/sonar_console.tscn"},
	{"name": "Seat", "path": "res://assets/models/furniture/pilot_seat/pilot_seat.tscn"},
]

var preset: int = -1
var samples: Node3D
var assets: Node3D
var key_light: OmniLight3D
var selector: OptionButton


## Every interior role: the roles in the roles folder that are RoleMaterial or TexturedRoleMaterial.
static func interior_roles() -> Array[StringName]:
	var out: Array[StringName] = []
	var files: PackedStringArray = DirAccess.get_files_at(RoleMaterial.ROLES_DIR)
	files.sort()
	for f: String in files:
		if f.ends_with(".tres") and RoleMaterial.lookup(f.get_basename()) != null:
			out.append(StringName(f.get_basename()))
	return out


func _ready() -> void:
	samples = Node3D.new()
	samples.name = "Samples"
	add_child(samples)
	var roles: Array[StringName] = interior_roles()
	for i: int in roles.size():
		var s: Node3D = _sample(roles[i])
		s.position = Vector3((i % COLUMNS) * PITCH.x, -(i / COLUMNS) * PITCH.y, 0.0)
		samples.add_child(s)
	var rows: int = (roles.size() + COLUMNS - 1) / COLUMNS
	assets = Node3D.new()
	assets.name = "RealAssets"
	assets.position = Vector3(0.0, -rows * PITCH.y - 1.0, 0.0)
	add_child(assets)
	for i: int in REAL_ASSETS.size():
		var spec: Dictionary = REAL_ASSETS[i]
		var ps: PackedScene = load(spec["path"]) as PackedScene
		if ps == null:
			continue
		var inst: Node3D = ps.instantiate() as Node3D
		inst.name = spec["name"]
		inst.position = Vector3(i * 3.0, 0.0, 0.0)
		assets.add_child(inst)
	key_light = OmniLight3D.new()
	key_light.name = "KeyLight"
	key_light.omni_range = 40.0
	key_light.position = Vector3(COLUMNS * PITCH.x * 0.5, 2.0, 4.0)
	add_child(key_light)
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Palette.main().color(&"info_black")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Palette.main().color(&"light_cabin")
	env.ambient_light_energy = 0.15
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	add_child(we)
	_build_ui()
	set_preset(0)


## One role's sample: flat panel, chamfered box, cylinder and seat in that role, with a label.
func _sample(role: StringName) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Sample_%s" % role
	var mat: Material = RoleMaterial.lookup(String(role))
	var panel: BoxMesh = BoxMesh.new()
	panel.size = Vector3(0.5, 0.4, 0.02)
	_add(root, "Panel", panel, mat, Vector3(-0.3, 0.25, 0.0))
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(0.3, 0.3, 0.3)
	_add(root, "ChamferedBox", box, mat, Vector3(0.3, 0.25, 0.0))
	var cut: BoxMesh = BoxMesh.new()
	cut.size = Vector3(0.255, 0.255, 0.3)
	# A second, smaller box turned 45 degrees about Z cuts the four edges into a chamfered box.
	_add(root, "ChamferedBoxCut", cut, mat, Vector3(0.3, 0.25, 0.0), 45.0)
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = 0.12
	cyl.bottom_radius = 0.12
	cyl.height = 0.35
	cyl.radial_segments = 24
	_add(root, "Cylinder", cyl, mat, Vector3(0.7, 0.25, 0.0))
	var base: BoxMesh = BoxMesh.new()
	base.size = Vector3(0.25, 0.08, 0.25)
	_add(root, "SeatBase", base, mat, Vector3(1.1, 0.12, 0.0))
	var back: BoxMesh = BoxMesh.new()
	back.size = Vector3(0.25, 0.28, 0.06)
	_add(root, "SeatBack", back, mat, Vector3(1.1, 0.3, -0.1))
	var label: Label3D = Label3D.new()
	label.name = "Label"
	label.text = String(role)
	label.pixel_size = 0.004
	label.font_size = 32
	label.position = Vector3(0.5, -0.05, 0.05)
	label.modulate = Palette.main().color(&"sub_aluminium")
	label.no_depth_test = true
	root.add_child(label)
	return root


func _add(parent: Node3D, node_name: String, mesh: Mesh, mat: Material, pos: Vector3, roll_deg: float = 0.0) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees.z = roll_deg
	parent.add_child(mi)


func _build_ui() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.name = "Controls"
	add_child(layer)
	selector = OptionButton.new()
	selector.name = "LightSelector"
	selector.position = Vector2(12, 12)
	for p: Dictionary in PRESETS:
		selector.add_item(String(p["name"]))
	selector.item_selected.connect(set_preset)
	layer.add_child(selector)


func _unhandled_key_input(event: InputEvent) -> void:
	var k: InputEventKey = event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode >= KEY_1 and k.keycode < KEY_1 + PRESETS.size():
		set_preset(k.keycode - KEY_1)


## Switches to light preset `index` (cabin, stealth red, work).
func set_preset(index: int) -> void:
	preset = clampi(index, 0, PRESETS.size() - 1)
	var p: Dictionary = PRESETS[preset]
	key_light.light_color = Palette.main().color(p["swatch"])
	key_light.light_energy = float(p["energy"])
	if selector != null:
		selector.select(preset)
