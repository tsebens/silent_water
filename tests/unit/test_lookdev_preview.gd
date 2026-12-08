extends TestCase
## The look-dev preview ticks creature behaviour in place: the root keeps its position while bones move.

const SCENE: String = "res://assets/palette/lookdev/lookdev.tscn"


func _previews(root: Node) -> Array[LookdevPreview]:
	var out: Array[LookdevPreview] = []
	for n: Node in root.find_children("*", "LookdevPreview", true, false):
		out.append(n as LookdevPreview)
	return out


func _skeleton(target: Node3D) -> Skeleton3D:
	return target.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


## Sum over bones of how far the local pose differs from where it was.
func _poses(skel: Skeleton3D) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for i: int in skel.get_bone_count():
		out.append(skel.get_bone_pose(i))
	return out


func _moved(before: Array[Transform3D], after: Array[Transform3D]) -> int:
	var n: int = 0
	for i: int in before.size():
		if not before[i].is_equal_approx(after[i]):
			n += 1
	return n


func _check_kind(kind: LookdevPreview.Kind, label: String) -> void:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var seen: int = 0
	for p: LookdevPreview in _previews(root):
		if p.kind() != kind:
			continue
		seen += 1
		var skel: Skeleton3D = _skeleton(p.target)
		var root_pos: Vector3 = p.target.position
		var root_global: Vector3 = p.target.global_position
		var before: Array[Transform3D] = _poses(skel)
		var most: int = 0
		for f: int in 40:
			p.tick(0.05)
			most = maxi(most, _moved(before, _poses(skel)))
		expect(most > 0, "%s: a bone moves (%s)" % [label, p.target.name])
		expect(p.target.position == root_pos, "%s: root keeps its position (%s)" % [label, p.target.name])
		expect(p.target.global_position == root_global, "%s: root keeps its global position" % label)
	expect(seen > 0, "the diorama has a %s preview" % label)
	root.queue_free()


func test_swimmer() -> void:
	_check_kind(LookdevPreview.Kind.SWIM, "swimmer")


func test_jelly() -> void:
	_check_kind(LookdevPreview.Kind.PULSE, "jelly")


func test_kelp_and_seaweed() -> void:
	_check_kind(LookdevPreview.Kind.SWAY, "kelp or seaweed")


func test_every_preview_runs() -> void:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var targets: Array[String] = []
	for p: LookdevPreview in _previews(root):
		expect(p.kind() != LookdevPreview.Kind.NONE, "%s runs" % p.name)
		targets.append(p.target.name)
	expect(targets.has("Kelp") and targets.has("Seaweed") and targets.has("Jelly") and targets.has("Fish1"), "kelp, seaweed, jelly and a fish are previewed")
	root.queue_free()


func test_clear_returns_skeleton_to_rest() -> void:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var p: LookdevPreview = root.get_node("Vignette/PreviewJelly") as LookdevPreview
	var skel: Skeleton3D = _skeleton(p.target)
	var rest: Array[Transform3D] = []
	for i: int in skel.get_bone_count():
		rest.append(skel.get_bone_rest(i))
	for f: int in 10:
		p.tick(0.05)
	p.clear()
	expect(_moved(rest, _poses(skel)) == 0, "poses are back at rest after clear")
	expect(p.kind() == LookdevPreview.Kind.NONE, "static after clear")
	root.queue_free()


func test_missing_target_stays_static() -> void:
	var p: LookdevPreview = LookdevPreview.new()
	p.tuning = SwimTuning.new()
	runner.add_child(p)
	p.tick(0.1)
	expect(p.kind() == LookdevPreview.Kind.NONE, "no target, nothing runs")
	p.queue_free()
