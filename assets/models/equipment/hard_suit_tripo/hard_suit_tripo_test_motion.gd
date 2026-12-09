class_name HardSuitTripoTestMotion
extends RefCounted
## Test motions for the Tripo-route hard suit (#2281), built in code on the Tripo biped's own bone names. They exist to
## see how the rig and the parts deform in Godot; they are not game animation. Each key is a swing about an axis of the
## suit's own frame (X across the body, Y up, Z forward), taken relative to the bone's parent, on top of the rest pose.

const STEPS: int = 16


## A walk on the spot: thighs swing, knees bend on the lifted leg, arms counter-swing, the spine turns a little.
static func walk(skeleton: Skeleton3D, path: NodePath) -> Animation:
	var anim: Animation = _new(1.4)
	for side: String in ["L", "R"]:
		var phase: float = 0.0 if side == "L" else PI
		_swing(anim, skeleton, path, side + "_Thigh", Vector3.RIGHT,
			func(t: float) -> float: return -deg_to_rad(24.0) * sin(t + phase))
		_swing(anim, skeleton, path, side + "_Calf", Vector3.RIGHT,
			func(t: float) -> float: return deg_to_rad(38.0) * maxf(0.0, cos(t + phase)))
		_swing(anim, skeleton, path, side + "_Upperarm", Vector3.RIGHT,
			func(t: float) -> float: return deg_to_rad(18.0) * sin(t + phase))
		_swing(anim, skeleton, path, side + "_Forearm", Vector3.RIGHT,
			func(t: float) -> float: return -deg_to_rad(14.0) * (1.0 + sin(t + phase)))
	_swing(anim, skeleton, path, "Spine01", Vector3.UP, func(t: float) -> float: return deg_to_rad(5.0) * sin(t))
	return anim


## Both arms raised to the side and lowered, elbows bending at the top, the head turning: the hard case for the
## shoulder plates and the arm joints.
static func reach(skeleton: Skeleton3D, path: NodePath) -> Animation:
	var anim: Animation = _new(3.0)
	for side: String in ["L", "R"]:
		var bone: int = skeleton.find_bone(side + "_Upperarm")
		if bone < 0:
			continue
		var out: float = signf(skeleton.get_bone_global_rest(bone).origin.x)
		_swing(anim, skeleton, path, side + "_Upperarm", Vector3.BACK,
			func(t: float) -> float: return out * deg_to_rad(65.0) * (0.5 - 0.5 * cos(t)))
		_swing(anim, skeleton, path, side + "_Forearm", Vector3.RIGHT,
			func(t: float) -> float: return -deg_to_rad(60.0) * (0.5 - 0.5 * cos(t)))
	_swing(anim, skeleton, path, "Head", Vector3.UP, func(t: float) -> float: return deg_to_rad(30.0) * sin(t))
	return anim


static func _new(length: float) -> Animation:
	var anim: Animation = Animation.new()
	anim.length = length
	anim.loop_mode = Animation.LOOP_LINEAR
	return anim


## Adds a rotation track for `bone`: at each step, the rest pose turned by `angle.call(t)` (t from 0 to TAU over the
## loop) about `axis` of the suit's frame, as the parent sees it at rest. A bone the skeleton lacks is skipped.
static func _swing(anim: Animation, skeleton: Skeleton3D, path: NodePath, bone: String, axis: Vector3, angle: Callable) -> void:
	var index: int = skeleton.find_bone(bone)
	if index < 0:
		return
	var parent: int = skeleton.get_bone_parent(index)
	var frame: Quaternion = Quaternion.IDENTITY
	if parent >= 0:
		frame = skeleton.get_bone_global_rest(parent).basis.get_rotation_quaternion()
	var rest: Quaternion = skeleton.get_bone_rest(index).basis.get_rotation_quaternion()
	var track: int = anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(track, NodePath("%s:%s" % [path, bone]))
	for i: int in range(STEPS + 1):
		var t: float = TAU * float(i) / float(STEPS)
		var turn: Quaternion = Quaternion(axis, float(angle.call(t)))
		anim.rotation_track_insert_key(track, anim.length * float(i) / float(STEPS), frame.inverse() * turn * frame * rest)
