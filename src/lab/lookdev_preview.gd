@tool
class_name LookdevPreview
extends Node
## Animation in place for the look-dev diorama, live in the editor viewport. It makes the creature behaviour that fits
## `tuning` on `target`, then ticks it every frame: swimmers swim on the spot, jellies pulse, kelp and seaweed sway.
## Nothing here moves the target's root: the behaviours only pose bones, and travel (a spawner's or a mover's job) is
## never created. The behaviour's own per-frame update is switched off so only this node ticks it, once.
##
## The tuning's type picks the behaviour: [SwimTuning] -> [SwimModifier], [PulseTuning] -> [PulseModifier],
## [SeaweedSwayTuning] -> [SeaweedSway] (kelp and seaweed). Bones are found by the tuning's names; a missing bone is
## a push_error and the target stays static.

enum Kind { NONE, SWIM, PULSE, SWAY }

## The rigged asset to animate (an instanced generated scene with a Skeleton3D).
@export var target: Node3D
## The behaviour's tuning Resource; its type picks the behaviour.
@export var tuning: Resource
## 0 to 1: swim speed or pulse intensity (an idle swim sway at 0). Ignored by sway.
@export_range(0.0, 1.0, 0.05) var intensity: float = 0.4
## Sway: current strength 0 to 1 (0 sways in place, leaning nowhere).
@export_range(0.0, 1.0, 0.05) var current: float = 0.3
## Sway: horizontal current direction, in the target's space.
@export var current_direction: Vector3 = Vector3(1.0, 0.0, 0.0)
## Ticks the animation. Untick to freeze the pose in the editor.
@export var running: bool = true

## The behaviour node this made, or null while static.
var behaviour: Node = null

var _skeleton: Skeleton3D = null


## Which behaviour a tuning resource drives.
static func kind_of(t: Resource) -> Kind:
	if t is SwimTuning:
		return Kind.SWIM
	if t is PulseTuning:
		return Kind.PULSE
	if t is SeaweedSwayTuning:
		return Kind.SWAY
	return Kind.NONE


func _ready() -> void:
	build()


func _exit_tree() -> void:
	clear()


## (Re)make the behaviour. Leaves the target static, with a push_error, when it cannot run.
func build() -> void:
	clear()
	if target == null or tuning == null:
		return
	var found: Array[Node] = target.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		push_error("LookdevPreview: no Skeleton3D under %s" % target.name)
		return
	_skeleton = found[0] as Skeleton3D
	match kind_of(tuning):
		Kind.SWIM:
			var m: SwimModifier = SwimModifier.attach(target, tuning as SwimTuning)
			if m != null:
				m.active = false
				m.set_speed(intensity)
				behaviour = m
		Kind.PULSE:
			var m: PulseModifier = PulseModifier.attach(target, tuning as PulseTuning)
			if m != null:
				m.active = false
				m.set_intensity(intensity)
				behaviour = m
		Kind.SWAY:
			var s: SeaweedSway = SeaweedSway.new()
			s.tuning = tuning as SeaweedSwayTuning
			target.add_child(s)
			s.set_process(false)
			if s.ready_ok:
				behaviour = s
			else:
				target.remove_child(s)
				s.free()
		_:
			push_error("LookdevPreview: no behaviour for tuning %s" % tuning)


## Drop the behaviour and put the skeleton back at rest.
func clear() -> void:
	if behaviour != null and is_instance_valid(behaviour):
		var p: Node = behaviour.get_parent()
		if p != null:
			p.remove_child(behaviour)
		behaviour.free()
	behaviour = null
	if _skeleton != null and is_instance_valid(_skeleton):
		_skeleton.reset_bone_poses()
	_skeleton = null


## The kind of behaviour running, NONE while static.
func kind() -> Kind:
	return Kind.NONE if behaviour == null else kind_of(tuning)


func _process(delta: float) -> void:
	if running:
		tick(delta)


## Advance the animation by `delta` seconds and write the pose.
func tick(delta: float) -> void:
	if behaviour == null:
		return
	var dt: float = minf(delta, 0.1)
	if behaviour is SwimModifier:
		var m: SwimModifier = behaviour as SwimModifier
		m.set_speed(intensity)
		m.advance(dt)
		m.pose()
	elif behaviour is PulseModifier:
		var m: PulseModifier = behaviour as PulseModifier
		m.set_intensity(intensity)
		m.advance(dt)
		m.pose()
	elif behaviour is SeaweedSway:
		var s: SeaweedSway = behaviour as SeaweedSway
		s.set_current(current_direction, current)
		s.advance(dt)
		s.pose()
