extends TestCase
## Whole-group check for organic surface materials (M28.21, #1777): every surface of every organic asset has a role,
## every role has a family (bar the justified exceptions), and no organic role points at a sub, infrastructure or
## information swatch.

const ORGANICS_DIR: String = "res://assets/models/organics/"
const BORROWED: PackedStringArray = ["sub_", "infra_", "info_"]
const ASSET_COUNT: int = 47
## Roles with no family, each justified. Eyes and cavities are small flat shapes with no surface to carry detail;
## fins are thin plain membranes (docs/palette.md, reef fish roles); the seagrass sand pad is a base, not an organism.
const NO_FAMILY: Dictionary = {
	"angelfish_eye": "eye", "anglerfish_eye": "eye", "herring_eye": "eye", "lanternfish_eye": "eye",
	"lanternfish_pupil": "pupil", "moray_eye": "eye", "octopus_eye": "eye", "sailfish_eye": "eye",
	"shark_eye": "eye", "stingray_eye": "eye", "turtle_eye": "eye", "creature_isopod_eye": "eye",
	"angelfish_fin_blue": "plain fin", "angelfish_fin_yellow": "plain fin", "blue_tang_fin_blue": "plain fin",
	"blue_tang_fin_yellow": "plain fin", "clownfish_fin_white": "plain fin", "clownfish_fin_black": "plain fin",
	"clownfish_fin_orange": "plain fin", "herring_fin": "plain fin",
	"seagrass_sand": "the sand pad under the seagrass, not part of the organism",
	"trim_black": "shared interior trim role (sub_black) used for the fish's eye and marking colour; a rename is a follow-up",
}
## Roles allowed to sit on a sub, infrastructure or information swatch.
const BORROWED_OK: Dictionary = {
	"trim_black": "see NO_FAMILY",
	"glass": "clear glass over a bioluminescent body",
}


func _scene_of(slug: String) -> String:
	return "%s%s/%s.tscn" % [ORGANICS_DIR, slug, slug]


## role name -> WorldRoleMaterial, over every surface of every mesh in the asset.
func _roles_of(slug: String) -> Dictionary:
	var out: Dictionary = {}
	var path: String = _scene_of(slug)
	if not FileAccess.file_exists(path):
		path = path.replace(".tscn", ".glb")
	var root: Node = (load(path) as PackedScene).instantiate()
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (n as MeshInstance3D).mesh
		if mesh == null:
			continue
		for i: int in mesh.get_surface_count():
			var mat: Material = mesh.surface_get_material(i)
			out["%s#%d" % [n.name, i]] = mat
	root.free()
	return out


func _slugs() -> PackedStringArray:
	var out: PackedStringArray = DirAccess.get_directories_at(ORGANICS_DIR)
	out.sort()
	return out


func test_there_are_47_organic_assets() -> void:
	expect_eq(_slugs().size(), ASSET_COUNT)


func test_every_surface_has_a_role_with_a_family_and_no_borrowed_paint() -> void:
	var used: Dictionary = {}
	for slug: String in _slugs():
		var surfaces: Dictionary = _roles_of(slug)
		expect(not surfaces.is_empty(), "%s has surfaces" % slug)
		for key: String in surfaces:
			var mat: Material = surfaces[key] as Material
			if mat == null:
				expect(false, "%s %s has no role material" % [slug, key])
				continue
			var role: String = mat.resource_name
			used[role] = mat
			expect(role != "", "%s %s has a role name" % [slug, key])
	expect(used.size() > 100, "found the organic roles (%d)" % used.size())
	for role: String in used:
		var mat: Material = used[role]
		if not NO_FAMILY.has(role):
			expect(mat.get("surface") != null, "role %s has no family" % role)
		if BORROWED_OK.has(role):
			continue
		for prop: String in ["swatch", "pattern"]:
			var swatch: String = String(mat.get(prop) if mat.get(prop) != null else "")
			for p: String in BORROWED:
				expect(not swatch.begins_with(p), "role %s %s points at %s" % [role, prop, swatch])


func test_exceptions_are_still_used() -> void:
	var seen: Dictionary = {}
	for slug: String in _slugs():
		for key: String in _roles_of(slug):
			var m: Material = _roles_of(slug)[key]
			if m != null:
				seen[m.resource_name] = true
	for role: String in NO_FAMILY:
		expect(seen.has(role), "exception %s is no longer used; drop it" % role)
