extends TestCase
## The review-shot tool's opt-in "day" light kind (tests/scene_shot.gd): the day preset's sky and sun, and a return to the
## neutral rig for any camera after it.

var _shot: Node3D


func before_each() -> void:
	_shot = (load("res://tests/scene_shot.gd") as GDScript).new() as Node3D
	_shot.call("_lights")


func after_each() -> void:
	_shot.free()


func _env() -> Environment:
	return (_shot.get("_env") as WorldEnvironment).environment


func test_day_uses_the_day_preset() -> void:
	var preset: LightPreset = load("res://src/world/presets/day.tres") as LightPreset
	_shot.call("_set_light", "day")
	expect(_env().background_color.is_equal_approx(preset.sky_color), "background is the sky swatch")
	expect(not _env().fog_enabled, "no fog")
	var key: DirectionalLight3D = _shot.get("_key") as DirectionalLight3D
	expect_near(key.light_energy, preset.sun_energy)
	var toward_sun: Vector3 = -key.transform.basis.z
	expect(toward_sun.is_equal_approx(-preset.sun_direction.normalized()), "the light travels away from the sun")


func test_white_after_day_is_as_before() -> void:
	var before_rot: Vector3 = (_shot.get("_key") as DirectionalLight3D).rotation_degrees
	_shot.call("_set_light", "day")
	_shot.call("_set_light", "white")
	var key: DirectionalLight3D = _shot.get("_key") as DirectionalLight3D
	expect(key.rotation_degrees.is_equal_approx(before_rot), "key rotation restored")
	expect(key.shadow_enabled, "shadows back on")
	expect_near(_env().ambient_light_energy, 0.45)
