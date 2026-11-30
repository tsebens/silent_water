extends TestCase
## The cauliflower jelly rig demo loads, moves the bones, and keys 1, 2, 3 pick three intensities.

const DEMO: String = "res://assets/models/organics/cauliflower_jelly/cauliflower_jelly_rig_demo.tscn"


func test_demo_loads_moves_bones_and_keys_pick_three_intensities() -> void:
	var d: MoonJellyRigDemo = (load(DEMO) as PackedScene).instantiate() as MoonJellyRigDemo
	runner.add_child(d)
	expect(d.pulse != null and d.pulse.ready_ok, "demo attached the pulse")
	expect(d.pulse.tuning.resource_path.ends_with("cauliflower_jelly_pulse_tuning.tres"), "uses the cauliflower tuning")
	var seen: Array[float] = []
	for k: Key in [KEY_1, KEY_2, KEY_3]:
		expect(d.handle_key(k), "key handled")
		seen.append(d.pulse.intensity)
	expect(seen[0] != seen[1] and seen[1] != seen[2] and seen[0] != seen[2], "three distinct intensities")
	expect(not d.handle_key(KEY_Z), "other keys ignored")
	var sk: Skeleton3D = d.jelly.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var i: int = sk.find_bone("rim_0")
	d.pulse.set_phase(0.0)
	d.pulse.pose()
	var before: Quaternion = sk.get_bone_pose_rotation(i)
	d.pulse.advance(0.8)
	d.pulse.pose()
	expect(sk.get_bone_pose_rotation(i) != before, "bones moved")
	d.free()
