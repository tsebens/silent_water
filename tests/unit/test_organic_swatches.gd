extends TestCase
## Organics have their own paint (M28.10, #1766): no role an organic asset uses borrows a sub, infrastructure or
## information swatch, bar the shared roles listed below.

const ROLES_DIR: String = "res://assets/palette/roles/"
const ORGANICS_DIR: String = "res://assets/models/organics/"
const SCRIPTS_DIR: String = "res://tools/cadkit/scenes/"
const BORROWED: PackedStringArray = ["sub_", "infra_", "info_"]
const NEW_SWATCHES: PackedStringArray = [
	"fish_slate", "fish_silver", "fish_fin_smoke", "clown_orange", "fish_white", "tang_yellow", "organic_black",
	"octopus_umber", "octopus_teal", "sucker_cream", "squid_rose", "star_ochre", "coral_tan", "polyp_cream",
	"organic_umber", "sponge_amber", "urchin_purple", "jelly_milk", "nettle_maroon", "mane_crimson", "atolla_red",
	"stipe_brown", "mussel_shell",
]
## Shared roles an organic asset still uses that belong to something else.
const EXCEPTIONS: Dictionary = {
	"trim_black": "interior trim role (sub_black), also used by the cabin: the fish's eye and marking colour needs a role rename, left to a follow-up",
	"infra_metal": "the anglerfish's lure housing is infrastructure metal",
	"concrete": "the anglerfish's lure housing is infrastructure concrete",
	"glass": "clear glass over a bioluminescent body",
	"indicator_ok": "a glowing green lamp on the crystal jelly; the glow is a light swatch",
}


func _swatch_of(role: String) -> String:
	var text: String = FileAccess.get_file_as_string(ROLES_DIR + role + ".tres")
	for line: String in text.split("\n"):
		if line.begins_with("swatch = "):
			return line.trim_prefix("swatch = &\"").trim_suffix("\"")
	return ""


func _is_borrowed(swatch: String) -> bool:
	for p: String in BORROWED:
		if swatch.begins_with(p):
			return true
	return false


## Role names quoted in the build scripts of the organic assets.
func _organic_roles() -> PackedStringArray:
	var roles: Dictionary = {}
	for f: String in DirAccess.get_files_at(ROLES_DIR):
		if f.ends_with(".tres"):
			roles[f.get_basename()] = true
	var found: Dictionary = {}
	for slug: String in DirAccess.get_directories_at(ORGANICS_DIR):
		var path: String = SCRIPTS_DIR + slug + ".py"
		if not FileAccess.file_exists(path):
			continue
		var text: String = FileAccess.get_file_as_string(path)
		for role: String in roles:
			if text.contains("\"" + role + "\""):
				found[role] = true
	return PackedStringArray(found.keys())


func test_organic_roles_do_not_borrow_sub_or_infrastructure_paint() -> void:
	var roles: PackedStringArray = _organic_roles()
	expect(roles.size() > 15, "found the organic roles (%d)" % roles.size())
	for role: String in roles:
		var swatch: String = _swatch_of(role)
		if EXCEPTIONS.has(role):
			continue
		expect(not _is_borrowed(swatch), "%s points at %s" % [role, swatch])
	for role: String in ["fish_back", "fish_flank", "fish_fin", "fish_orange", "fish_white", "fish_yellow", "organic_ochre", "organic_umber", "octopus_sucker", "octopus_eye", "creature_isopod_eye"]:
		expect(not _is_borrowed(_swatch_of(role)), "%s is retargeted" % role)


func test_exceptions_are_still_used() -> void:
	var roles: PackedStringArray = _organic_roles()
	for role: String in EXCEPTIONS:
		expect(roles.has(role), "exception %s is no longer used by an organic; drop it" % role)


func test_new_swatches_exist_clear_of_information_and_readable() -> void:
	var pal: Palette = Palette.main()
	for s: String in NEW_SWATCHES:
		expect(pal.paint.has(StringName(s)), "%s exists" % s)
		var c: Color = pal.color(StringName(s))
		expect(not Palette.in_information_band(c), "%s sits in the information band" % s)
		expect(c.v >= 0.08, "%s too dark to read (v %.2f)" % [s, c.v])


func test_approved_values() -> void:
	var pal: Palette = Palette.main()
	for pair: Array in [[&"fish_slate", "#3F5361"], [&"clown_orange", "#E4602C"], [&"mussel_shell", "#2D2A33"], [&"coral_tan", "#C7A37C"]]:
		var c: Color = pal.color(pair[0])
		var want: Color = Color(pair[1])
		expect(absf(c.r - want.r) + absf(c.g - want.g) + absf(c.b - want.b) < 0.003, "%s is %s" % [pair[0], pair[1]])
