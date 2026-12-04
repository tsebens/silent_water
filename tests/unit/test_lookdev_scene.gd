extends TestCase
## The look-dev diorama (assets/palette/lookdev/lookdev.tscn): the bench, four saved cameras, and an environment that
## matches the game's.

const SCENE: String = "res://assets/palette/lookdev/lookdev.tscn"
const GAME: String = "res://src/game/game.tscn"
## The two colours are left out: SurfaceLighting sets them at runtime on the game's shared Environment.
const SAME: PackedStringArray = ["background_mode", "ambient_light_source", "ambient_light_energy", "tonemap_mode",
	"glow_enabled", "glow_intensity", "glow_strength", "glow_bloom", "glow_hdr_threshold", "fog_enabled",
	"fog_density", "fog_light_energy", "fog_sun_scatter", "fog_height", "fog_height_density",
	"tonemap_exposure", "tonemap_white", "adjustment_enabled", "ssao_enabled", "ssil_enabled", "sdfgi_enabled",
	"ambient_light_sky_contribution"]


## Read from disk, not the resource cache: a test that runs game.tscn earlier in the shard leaves its shared
## Environment changed (SurfaceLighting sets fog_density at runtime), and the cached copy would carry that (#2168).
func _env_of(path: String) -> Environment:
	var scene: PackedScene = ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as PackedScene
	var root: Node = scene.instantiate()
	var we: WorldEnvironment = root.find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment
	var env: Environment = we.environment
	root.free()
	return env


func test_loads_with_bench_and_cameras() -> void:
	var root: Node = (load(SCENE) as PackedScene).instantiate()
	runner.add_child(root)
	var bench: Node = root.get_node("Bench")
	expect(bench.get_node("GreyBall") is MeshInstance3D, "a mid-grey ball")
	expect(bench.get_node("ChromeBall") is MeshInstance3D, "a chrome ball")
	var chrome: StandardMaterial3D = (bench.get_node("ChromeBall") as MeshInstance3D).get_surface_override_material(0) as StandardMaterial3D
	expect(chrome.metallic > 0.9, "the chrome ball is metal")
	var pal: Palette = load(Palette.PATH) as Palette
	var swatches: Array[StringName] = []
	swatches.append_array(pal.paint.keys())
	swatches.append_array(pal.light.keys())
	for s: StringName in swatches:
		expect(bench.get_node("Tiles").has_node("Tile_%s" % s), "a tile for swatch %s" % s)
	expect(bench.get_node("Tiles").get_child_count() == swatches.size(), "one tile per swatch, no extras")
	var cams: Array[Node] = root.find_children("*", "Camera3D", true, false)
	expect(cams.size() == 4, "four camera viewpoints, got %d" % cams.size())
	expect(root.get_node("Vignette/ScoutSlot") is Marker3D, "the scout's place is marked")
	root.queue_free()


func test_environment_matches_game() -> void:
	var a: Environment = _env_of(SCENE)
	var b: Environment = _env_of(GAME)
	for p: String in SAME:
		expect(a.get(p) == b.get(p), "environment %s matches game.tscn" % p)
	expect(not a.volumetric_fog_enabled, "volumetric fog is off in the look-dev scene")
