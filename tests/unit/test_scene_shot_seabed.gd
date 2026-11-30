extends TestCase
## The review-shot tool's seabed mode for facilities (tests/scene_shot.gd): a ground patch at render time only,
## and the neutral-key variant of the sea preset.

var _shot: Node3D
var _scene: Node3D


func before_each() -> void:
	_shot = (load("res://tests/scene_shot.gd") as GDScript).new() as Node3D
	_shot.call("_lights")
	_scene = Node3D.new()
	var mi: MeshInstance3D = MeshInstance3D.new()
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(10, 4, 6)
	mi.mesh = box
	_scene.add_child(mi)
	_shot.add_child(_scene)


func after_each() -> void:
	_shot.free()


## The patch's [x0, x1, z0, z1] from its local position and size (the shot is not in the tree).
func _extent(g: MeshInstance3D) -> Array:
	var sz: Vector3 = (g.mesh as BoxMesh).size
	return [g.position.x - sz.x * 0.5, g.position.x + sz.x * 0.5, g.position.z - sz.z * 0.5, g.position.z + sz.z * 0.5]


func _env() -> Environment:
	return (_shot.get("_env") as WorldEnvironment).environment


func test_ground_at_zero_covers_footprint_plus_margin() -> void:
	var g: MeshInstance3D = _shot.call("add_seabed", _scene, []) as MeshInstance3D
	expect(g != null and g.get_parent() == _shot and g.get_parent() != _scene, "added to the shot, not the scene")
	var top: float = g.position.y + (g.mesh as BoxMesh).size.y * 0.5
	expect_near(top, 0.0)
	var e: Array = _extent(g)
	var m: float = float(_shot.get("SEABED_MARGIN"))
	expect(e[0] <= -5.0 - m + 0.001 and e[1] >= 5.0 + m - 0.001, "covers x plus margin")
	expect(e[2] <= -3.0 - m + 0.001 and e[3] >= 3.0 + m - 0.001, "covers z plus margin")


func test_ground_covers_the_pad_plus_margin() -> void:
	var g: MeshInstance3D = _shot.call("add_seabed", _scene, [-20.0, 30.0, -5.0, 40.0]) as MeshInstance3D
	var e: Array = _extent(g)
	var m: float = float(_shot.get("SEABED_MARGIN"))
	expect_near(float(e[0]), -20.0 - m)
	expect_near(float(e[1]), 30.0 + m)
	expect_near(float(e[2]), -5.0 - m)
	expect_near(float(e[3]), 40.0 + m)


func test_ground_is_the_sediment_role() -> void:
	var g: MeshInstance3D = _shot.call("add_seabed", _scene, []) as MeshInstance3D
	var mat: StandardMaterial3D = (g.mesh as BoxMesh).material as StandardMaterial3D
	expect_eq(mat.albedo_color, Palette.main().color(&"floor_silt"))


func test_neutral_key_is_warm_and_keeps_teal_fog_and_work_light() -> void:
	_shot.call("_set_light", "sea_key")
	var key: DirectionalLight3D = _shot.get("_key") as DirectionalLight3D
	var e: Environment = _env()
	expect(key.light_energy > 0.5, "key is on")
	expect(key.light_color.r > key.light_color.b, "key is warm")
	expect(key.light_color.r - key.light_color.b < 0.3, "but only slightly")
	expect(e.fog_enabled and (_shot.get("_work") as OmniLight3D).visible, "fog and work light")
	expect_eq(e.fog_light_color, OceanSurface.fog_color())
	expect_eq(e.ambient_light_color, Palette.main().color(&"env_teal"))
	expect(e.glow_enabled, "neon glows")


func test_other_presets_are_unchanged_after_sea_key() -> void:
	_shot.call("_set_light", "sea_key")
	_shot.call("_set_light", "white")
	var key: DirectionalLight3D = _shot.get("_key") as DirectionalLight3D
	expect_near(key.light_energy, 1.1)
	expect_eq(key.light_color, Color(1.0, 0.97, 0.92))
	expect(not _env().fog_enabled)
	_shot.call("_set_light", "red")
	expect_near(key.light_energy, 0.9)
	expect_eq(_env().ambient_light_color, Color(0.35, 0.05, 0.04))
	_shot.call("_set_light", "sea")
	expect_near(key.light_energy, 0.15)
	expect_eq(key.light_color, Palette.main().color(&"env_teal"))


func test_seabed_cameras_key_the_sea_ones_and_add_sea_only() -> void:
	var cams: Array = [
		{"name": "a", "pos": [0, 0, 0], "look_at": [0, 0, 1], "light": "sea"},
		{"name": "b", "pos": [0, 0, 0], "look_at": [0, 0, 1], "light": "white"},
		{"name": "c", "pos": [0, 0, 0], "look_at": [0, 0, 1], "light": "sea"},
	]
	var out: Array = _shot.call("seabed_cameras", cams)
	expect_eq(out.size(), 4)
	expect_eq(String(out[0]["light"]), "sea_key")
	expect_eq(String(out[1]["light"]), "white")
	expect_eq(String(out[2]["light"]), "sea_key")
	expect_eq(String(out[3]["name"]), "sea_only")
	expect_eq(String(out[3]["light"]), "sea")
	expect_eq(String(cams[0]["light"]), "sea", "input untouched")


func test_facility_scenes_hold_no_ground_node() -> void:
	var dir: DirAccess = DirAccess.open("res://assets/models/facilities")
	for slug: String in dir.get_directories():
		var path: String = "res://assets/models/facilities/%s/%s.tscn" % [slug, slug]
		if not FileAccess.file_exists(path):
			continue
		var text: String = FileAccess.get_file_as_string(path)
		expect(not text.contains("SeabedPatch") and not text.contains("floor_silt"), "%s has no ground" % slug)
		var inst: Node = (load(path) as PackedScene).instantiate()
		expect(inst.find_child("SeabedPatch", true, false) == null, "%s instance has no ground" % slug)
		inst.free()
