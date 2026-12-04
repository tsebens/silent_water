extends TestCase
## One RoleSurface per organic texture family (M28.8).

const FAMILIES: Array[String] = ["scales", "smooth_skin", "shell", "gelatinous", "porous", "fibrous", "spotted_glow", "spiny"]
const DIRECTIONAL: Array[String] = ["scales", "fibrous"]


func _surface(family: String) -> RoleSurface:
	return load("res://assets/palette/textures/%s/%s.tres" % [family, family]) as RoleSurface


func _import_text(tex: Texture2D) -> String:
	return FileAccess.get_file_as_string(tex.resource_path + ".import")


func test_every_family_surface_loads_with_valid_values() -> void:
	for f: String in FAMILIES:
		var s: RoleSurface = _surface(f)
		expect(s != null, "%s surface loads" % f)
		if s == null:
			continue
		for t: Texture2D in [s.detail, s.normal, s.roughness, s.mask]:
			expect(t != null, "%s texture loads" % f)
		expect(s.tiling > 0.0, "%s tiling positive" % f)
		expect(s.detail_strength >= 0.0 and s.detail_strength <= 1.0, "%s detail strength in 0..1" % f)
		expect(s.normal_strength >= 0.0 and s.normal_strength <= 1.0, "%s normal strength in 0..1" % f)
		expect(s.roughness_strength >= 0.0 and s.roughness_strength <= 1.0, "%s roughness strength in 0..1" % f)


func test_only_normal_textures_import_as_normal_maps() -> void:
	for f: String in FAMILIES:
		var s: RoleSurface = _surface(f)
		if s == null:
			continue
		expect(_import_text(s.normal).contains("compress/normal_map=1"), "%s normal is a normal map" % f)
		for t: Texture2D in [s.detail, s.roughness, s.mask]:
			expect(not _import_text(t).contains("compress/normal_map=1"), "%s %s is not a normal map" % [f, t.resource_path.get_file()])


func test_only_directional_families_carry_an_orientation() -> void:
	for f: String in FAMILIES:
		var s: RoleSurface = _surface(f)
		if s == null:
			continue
		if f in DIRECTIONAL:
			expect(s.orientation != RoleSurface.Direction.NONE, "%s has an orientation" % f)
		else:
			expect(s.orientation == RoleSurface.Direction.NONE, "%s has none" % f)
