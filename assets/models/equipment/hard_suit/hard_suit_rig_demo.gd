class_name HardSuitRigDemo
extends Node3D
## Review demo for the hard suit: cycles poses that exercise every joint (arms raised and reaching, knees bent in a
## crouch, a step) on the shared crew skeleton. Keys 1 to 4 switch the crew slot (band colour and plate numbers).
## Camera keys come from DemoCamera.

## Seconds to blend into each pose, and to hold it.
const BLEND_SECONDS: float = 1.0
const HOLD_SECONDS: float = 0.8

## Poses: bone name -> euler rotation in degrees (X pitch, Y yaw, Z roll), relative to rest. Left is -X.
const POSES: Array[Dictionary] = [
	{},
	{  # both arms raised
		"upper_arm_L": Vector3(0, 0, 100), "upper_arm_R": Vector3(0, 0, -100),
		"forearm_L": Vector3(0, 0, 20), "forearm_R": Vector3(0, 0, -20),
		"hand_L": Vector3(0, 0, 15), "hand_R": Vector3(0, 0, -15),
		"head": Vector3(-15, 0, 0),
	},
	{  # reaching forward
		"upper_arm_L": Vector3(-80, 0, 0), "upper_arm_R": Vector3(-80, 0, 0),
		"forearm_L": Vector3(-20, 0, 0), "forearm_R": Vector3(-20, 0, 0),
		"hand_L": Vector3(-20, 0, 0), "hand_R": Vector3(-20, 0, 0),
		"spine": Vector3(10, 0, 0), "chest": Vector3(10, 0, 0), "neck": Vector3(5, 0, 0),
	},
	{  # crouch
		"hips": Vector3(0, 0, 0),
		"thigh_L": Vector3(-70, 0, 0), "thigh_R": Vector3(-70, 0, 0),
		"shin_L": Vector3(110, 0, 0), "shin_R": Vector3(110, 0, 0),
		"foot_L": Vector3(-40, 0, 0), "foot_R": Vector3(-40, 0, 0),
		"spine": Vector3(25, 0, 0), "backpack": Vector3(5, 0, 0),
		"upper_arm_L": Vector3(-30, 0, 0), "upper_arm_R": Vector3(-30, 0, 0),
		"forearm_L": Vector3(-50, 0, 0), "forearm_R": Vector3(-50, 0, 0),
	},
	{  # step with the left leg, arms swing
		"thigh_L": Vector3(-35, 0, 0), "shin_L": Vector3(45, 0, 0), "foot_L": Vector3(-10, 0, 0),
		"thigh_R": Vector3(15, 0, 0),
		"upper_arm_L": Vector3(25, 0, 0), "upper_arm_R": Vector3(-30, 0, 0),
		"forearm_L": Vector3(-20, 0, 0), "forearm_R": Vector3(-35, 0, 0),
		"shoulder_L": Vector3(0, 5, 0), "shoulder_R": Vector3(0, 5, 0),
	},
	{  # step with the right leg
		"thigh_R": Vector3(-35, 0, 0), "shin_R": Vector3(45, 0, 0), "foot_R": Vector3(-10, 0, 0),
		"thigh_L": Vector3(15, 0, 0),
		"upper_arm_R": Vector3(25, 0, 0), "upper_arm_L": Vector3(-30, 0, 0),
		"forearm_R": Vector3(-20, 0, 0), "forearm_L": Vector3(-35, 0, 0),
	},
]

@onready var suit: Node3D = $HardSuit as Node3D
@onready var crew_slot: CrewSlot = $HardSuit/CrewSlot as CrewSlot

var skeleton: Skeleton3D
var _pose_index: int = 0
var _from: Dictionary = {}   ## bone name -> Quaternion at the start of the blend
var _clock: float = 0.0


func _ready() -> void:
	var found: Array[Node] = suit.find_children("*", "Skeleton3D", true, false)
	skeleton = null if found.is_empty() else found[0] as Skeleton3D
	_begin_blend()


func _process(delta: float) -> void:
	step(delta)


## Advance the pose cycle by `delta` seconds.
func step(delta: float) -> void:
	if skeleton == null:
		return
	_clock += delta
	var t: float = clampf(_clock / BLEND_SECONDS, 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	_apply_pose(POSES[_pose_index], t)
	if _clock >= BLEND_SECONDS + HOLD_SECONDS:
		_pose_index = (_pose_index + 1) % POSES.size()
		_begin_blend()


func _begin_blend() -> void:
	_clock = 0.0
	_from.clear()
	if skeleton == null:
		return
	for i: int in skeleton.get_bone_count():
		_from[skeleton.get_bone_name(i)] = skeleton.get_bone_pose_rotation(i)


func _apply_pose(pose: Dictionary, t: float) -> void:
	for i: int in skeleton.get_bone_count():
		var bone: String = skeleton.get_bone_name(i)
		var target: Quaternion = Quaternion.IDENTITY
		if pose.has(bone):
			var e: Vector3 = pose[bone] as Vector3
			target = Quaternion.from_euler(Vector3(deg_to_rad(e.x), deg_to_rad(e.y), deg_to_rad(e.z)))
		var from_q: Quaternion = _from.get(bone, Quaternion.IDENTITY) as Quaternion
		skeleton.set_bone_pose_rotation(i, from_q.slerp(target, t))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k: InputEventKey = event as InputEventKey
		if k.pressed and not k.echo:
			handle_key(k.keycode)


## Apply a key. Returns true when the key was one of ours (1 to 4).
func handle_key(keycode: Key) -> bool:
	var n: int = slot_for_key(keycode)
	if n < 0:
		return false
	crew_slot.set_slot(n)
	return true


## Slot for key 1 to 4; -1 for any other key.
static func slot_for_key(keycode: Key) -> int:
	if keycode >= KEY_1 and keycode <= KEY_4:
		return int(keycode - KEY_1) + 1
	return -1
