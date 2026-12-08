class_name HardSuitTripoDemo
extends Node3D
## Review demo for a Tripo-route suit (the hard suit and the dive suit share it): keys 1 to 4 switch the crew slot, which swaps the role behind the arm
## band (the suit's colours all come from palette roles). Keys 5 and 6 play the test motions on the rig (walk on the
## spot, arms raised), 0 returns to the rest pose. Camera keys come from DemoCamera.

@onready var suit: HardSuitTripo = $Suit as HardSuitTripo

var _player: AnimationPlayer


func _ready() -> void:
	_player = HardSuitTripoDemo.add_test_motions(suit)


## Gives `target` an AnimationPlayer holding the test motions ("walk", "reach"), or null if it has no skeleton.
static func add_test_motions(target: HardSuitTripo) -> AnimationPlayer:
	var found: Array[Node] = target.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return null
	var skeleton: Skeleton3D = found[0] as Skeleton3D
	var path: NodePath = target.get_path_to(skeleton)
	var library: AnimationLibrary = AnimationLibrary.new()
	library.add_animation(&"walk", HardSuitTripoTestMotion.walk(skeleton, path))
	library.add_animation(&"reach", HardSuitTripoTestMotion.reach(skeleton, path))
	var player: AnimationPlayer = AnimationPlayer.new()
	player.name = "TestMotions"
	target.add_child(player)
	player.add_animation_library(&"", library)
	return player


func _unhandled_key_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var slot: int = key.keycode - KEY_0
	if slot >= 1 and slot <= 4:
		suit.set_crew_slot(slot)
	elif _player != null and key.keycode == KEY_5:
		_play(&"walk")
	elif _player != null and key.keycode == KEY_6:
		_play(&"reach")
	elif _player != null and key.keycode == KEY_0:
		_play(&"")


## Plays one test motion from the rest pose (a motion only moves its own bones), or returns to rest for an empty name.
func _play(motion: StringName) -> void:
	_player.stop()
	for s: Node in suit.find_children("*", "Skeleton3D", true, false):
		(s as Skeleton3D).reset_bone_poses()
	if motion != &"":
		_player.play(motion)
