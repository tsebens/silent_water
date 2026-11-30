extends TestCase
## The abiotic rock entries: each class loads through the registry, points at a library scene, and filters by biome
## and landform as the concept lists. Boulders and outcrops collide; gravel and cobbles do not.

const OLD: Array[String] = ["rock_small", "rock_medium", "rock_large"]


func _def(id: StringName) -> DecorationDef:
	for d: DecorationDef in DecorationRegistry.load_dir().entries():
		if d.id == id:
			return d
	return null


func _check_scene(d: DecorationDef) -> void:
	expect(d.scene != null, "%s has a scene" % d.id)
	if d.scene != null:
		expect(d.scene.resource_path.begins_with("res://assets/decorations/rocks/"), "%s uses a library scene" % d.id)
	expect_eq(d.kind, DecorationDef.Kind.ABIOTIC_PROP, "%s is abiotic" % d.id)
	expect(d.density > 0.0 and d.scale_range.x > 0.0 and d.scale_range.y >= d.scale_range.x, "%s has density and scale" % d.id)


func test_gravel() -> void:
	var d: DecorationDef = _def(&"rock_gravel")
	expect(d != null, "rock_gravel registered")
	_check_scene(d)
	expect(d.fits(&"sediment_plain", &"flat", 2.0, 50.0))
	expect(d.fits(&"sediment_plain", &"footslope", 2.0, 50.0))
	expect(not d.fits(&"sediment_plain", &"peak", 2.0, 50.0))
	expect(not d.fits(&"hard_ground", &"flat", 2.0, 50.0))
	expect(not d.collides)
	var mud: DecorationDef = _def(&"rock_gravel_mud")
	expect(mud != null and mud.fits(&"mud_flat", &"flat", 2.0, 50.0), "gravel on mud flat")
	expect(mud.density < d.density, "mud flat gravel is sparser")
	expect(not mud.collides)


func test_cobbles() -> void:
	var d: DecorationDef = _def(&"rock_cobbles")
	expect(d != null, "rock_cobbles registered")
	_check_scene(d)
	expect(d.fits(&"sediment_plain", &"flat", 5.0, 50.0))
	expect(d.fits(&"hard_ground", &"ridge", 5.0, 50.0))
	expect(not d.fits(&"vent_field", &"flat", 5.0, 50.0))
	expect(not d.collides)


func test_boulders() -> void:
	var d: DecorationDef = _def(&"rock_boulders")
	expect(d != null, "rock_boulders registered")
	_check_scene(d)
	expect(d.fits(&"hard_ground", &"footslope", 30.0, 50.0))
	expect(d.fits(&"vent_field", &"footslope", 30.0, 50.0))
	expect(not d.fits(&"hard_ground", &"peak", 30.0, 50.0))
	expect(not d.fits(&"sediment_plain", &"footslope", 5.0, 50.0))
	expect(d.collides)
	expect(d.burial_depth > 0.0)


func test_outcrops() -> void:
	var d: DecorationDef = _def(&"rock_outcrops")
	expect(d != null, "rock_outcrops registered")
	_check_scene(d)
	for lf: StringName in [&"ridge", &"peak", &"shoulder", &"spur"]:
		expect(d.fits(&"hard_ground", lf, 30.0, 50.0), "outcrops on %s" % lf)
	expect(not d.fits(&"hard_ground", &"flat", 5.0, 50.0))
	expect(not d.fits(&"sediment_plain", &"ridge", 5.0, 50.0))
	expect(d.collides)


func test_placeholders_are_gone() -> void:
	for id: String in OLD:
		expect(_def(StringName(id)) == null, "%s removed" % id)
		expect(not FileAccess.file_exists("res://assets/decorations/%s.tres" % id))
	expect(not FileAccess.file_exists("res://src/terrain/decoration/rock_mesh.gd"))


func test_new_fields_default_to_old_behaviour() -> void:
	var d: DecorationDef = DecorationDef.new()
	expect_eq(d.burial_depth, 0.0)
	expect(d.align_to_normal)


func test_every_rock_class_lists_ten_variants() -> void:
	for id: StringName in [&"rock_gravel", &"rock_gravel_mud", &"rock_cobbles", &"rock_boulders", &"rock_outcrops"]:
		var d: DecorationDef = _def(id)
		expect_eq(d.scene_count(), 10, "%s draws from ten scenes" % id)
		var seen: Dictionary = {}
		for i: int in range(d.scene_count()):
			var s: PackedScene = d.scene_at(i)
			expect(s != null, "%s variant %d loads" % [id, i])
			if s != null:
				seen[s.resource_path] = true
		expect_eq(seen.size(), 10, "%s variants are distinct" % id)
