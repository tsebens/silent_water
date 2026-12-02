extends Node3D
## Review fixture for the rigged herring (#930): a sine wave travelling down spine1..spine4 and tail, growing toward the tail,
## with a small fin flutter. It is not the swim behaviour (#932). Open tests/herring_swim_demo.tscn in the editor and play it;
## tests/herring_swim_shot.tscn renders it as a contact sheet (tools/herring_swim_sheet.sh).

const PERIOD: float = 1.2                       ## seconds per loop
const WAVE_LAG: float = 0.16                    ## cycle fraction of delay per bone, nose to tail
const BODY_DEG: Dictionary = {"spine1": 5.0, "spine2": 10.0, "spine3": 18.0, "spine4": 26.0, "tail": 18.0}
const FLUTTER_DEG: Dictionary = {"dorsal": 3.0, "pectoral_l": 12.0, "pectoral_r": -12.0, "pelvic_l": 8.0, "pelvic_r": -8.0}

## The role whose surfaces the test-surface toggle swaps.
const BODY_ROLE: String = "herring_body"

var _skel: Skeleton3D
var _rest: Dictionary = {}
var _test_material: WorldRoleMaterial = null
## Whether the body wears the test surface (M28.4). Off: the herring's own role material.
var test_surface: bool = false:
	set(v):
		test_surface = v
		_apply_surface()


func _ready() -> void:
	_skel = find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for b: String in BODY_DEG.keys() + FLUTTER_DEG.keys():
		_rest[b] = _skel.get_bone_rest(_skel.find_bone(b)).basis.get_rotation_quaternion()
	apply(0.0)


func _unhandled_key_input(event: InputEvent) -> void:
	var k: InputEventKey = event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_T:
		test_surface = not test_surface


func _process(delta: float) -> void:
	apply(fmod(Time.get_ticks_msec() / 1000.0, PERIOD))


## Pose the bones for `t` seconds into the loop.
func apply(t: float) -> void:
	var phase: float = t / PERIOD
	var i: int = 0
	for b: String in BODY_DEG.keys():
		var a: float = deg_to_rad(float(BODY_DEG[b])) * sin(TAU * (phase - WAVE_LAG * i))
		_turn(b, Quaternion(Vector3.UP, a))
		i += 1
	for b: String in FLUTTER_DEG.keys():
		var a: float = deg_to_rad(float(FLUTTER_DEG[b])) * sin(TAU * (2.0 * phase - 0.3))
		_turn(b, Quaternion(Vector3.UP, a))


func _turn(bone: String, q: Quaternion) -> void:
	_skel.set_bone_pose_rotation(_skel.find_bone(bone), (_rest[bone] as Quaternion) * q)


## The material the toggle puts on the body: the body role's finish and swatch with the shared test surface and its
## dot mask as the pattern, so the pattern is visible on the fish and sticks to it as it swims.
func test_material() -> WorldRoleMaterial:
	if _test_material == null:
		var m: WorldRoleMaterial = WorldRoleMaterial.make(&"fish_silver", 0.6)
		m.metallic = 0.25
		m.surface = TestSurface.make()
		m.surface.tiling = 0.05  # one dot every 1.25 cm on a 25 cm fish
		m.pattern = &"fish_slate"
		m.mask_mode = WorldRoleMaterial.MaskMode.TEXTURE
		m.pattern_contrast = 8.0
		m.pattern_threshold = 0.5
		_test_material = m
	return _test_material


## The body's mesh instances and the surfaces on them that carry the body role.
func body_surfaces() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for n: Node in find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		for s: int in range(mi.mesh.get_surface_count()):
			var mat: Material = mi.mesh.surface_get_material(s)
			if mat != null and mat.resource_name.begins_with(BODY_ROLE):
				out.append({"mesh": mi, "surface": s})
	return out


func _apply_surface() -> void:
	for e: Dictionary in body_surfaces():
		var mi: MeshInstance3D = e["mesh"] as MeshInstance3D
		mi.set_surface_override_material(int(e["surface"]), test_material() if test_surface else null)
