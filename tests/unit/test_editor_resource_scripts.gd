extends TestCase
## The Terrain Lab's map view builds the dive inside the editor (#2507). The editor turns scripting off, so a `.tres` it
## loads whose script is not `@tool` comes back as a placeholder: its data is there but its methods can't be called
## ("Attempt to call a method on a placeholder instance"). The resources that build calls methods on must stay `@tool`.

## Scripts of resources loaded from files that the in-editor build calls methods on.
const BUILD_SCRIPTS: Array[String] = [
	"res://src/terrain/decoration/decoration_def.gd",
	"res://src/terrain/decoration/spawner_def.gd",
	"res://src/terrain/decoration/depth_bands.gd",
	"res://src/network/cable_tuning.gd",
]
## Every decoration entry (the rock library the formations use included) is read by the build.
const DECORATIONS_DIR: String = "res://assets/decorations"


func test_the_build_s_resource_scripts_are_tool_scripts() -> void:
	for p: String in BUILD_SCRIPTS:
		var s: GDScript = load(p) as GDScript
		expect(s != null and s.is_tool(), "%s is @tool" % p)


func test_every_decoration_entry_s_script_is_a_tool_script() -> void:
	var names: PackedStringArray = DirAccess.get_files_at(DECORATIONS_DIR)
	var seen: int = 0
	for n: String in names:
		if not n.ends_with(".tres"):
			continue
		var res: Resource = load(DECORATIONS_DIR.path_join(n))
		var s: GDScript = res.get_script() as GDScript if res != null else null
		if s == null:
			continue
		seen += 1
		expect(s.is_tool(), "%s's script %s is @tool" % [n, s.resource_path])
	expect(seen > 10, "decoration entries checked: %d" % seen)
