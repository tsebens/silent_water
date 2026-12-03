extends TestCase
## The family sheet script covers every organic surface and every default is set (M28.9).

const DIR: String = "res://assets/organic_textures/surfaces/"


func _surface_files() -> Array[String]:
	var out: Array[String] = []
	for f: String in DirAccess.get_files_at(DIR):
		if f.ends_with(".tres"):
			out.append(f.get_basename())
	out.sort()
	return out


func test_script_covers_every_surface() -> void:
	var files: Array[String] = _surface_files()
	var fam: Array[String] = OrganicFamilySheet.FAMILIES.duplicate()
	fam.sort()
	# Per-asset copies (`<asset>_<family>`, tiling only) are not families (M28.12).
	var shared: Array[String] = []
	for f: String in files:
		if not _is_asset_copy(f, fam):
			shared.append(f)
	expect(shared.size() == 8, "eight family surfaces, found %d" % shared.size())
	expect(shared == fam, "sheet families %s match surfaces %s" % [fam, shared])
	for f: String in files:
		if _is_asset_copy(f, fam):
			continue
		expect(fam.has(f), "%s is a family" % f)


func _is_asset_copy(file: String, fam: Array[String]) -> bool:
	if fam.has(file):
		return false
	for f: String in fam:
		if file.ends_with("_" + f):
			return true
	return false


func test_every_default_is_set() -> void:
	for f: String in _surface_files():
		var problems: Array[String] = OrganicFamilySheet.surface_problems(load(DIR + f + ".tres") as RoleSurface)
		expect(problems.is_empty(), "%s: %s" % [f, ", ".join(problems)])


func test_sheet_layout_covers_the_brief() -> void:
	expect(OrganicFamilySheet.SUBJECTS == ["sphere", "capsule", "herring"], "sphere, capsule, herring")
	expect(OrganicFamilySheet.DISTANCES_M.size() == 2, "near and far")
	expect(OrganicFamilySheet.DEPTHS_M.size() == 2, "two depths")
	expect(FileAccess.file_exists(OrganicFamilySheet.HERRING), "herring scene exists")
