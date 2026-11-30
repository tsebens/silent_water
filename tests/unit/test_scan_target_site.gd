extends TestCase
## ScanTarget shows the generated sensor array (#1142) and keeps its objective plumbing.


func _target() -> ScanTarget:
	var t: ScanTarget = ScanTarget.new()
	runner.add_child(t)
	return t


func test_scene_is_a_child_and_groups_are_kept() -> void:
	var t: ScanTarget = _target()
	var site: Node3D = t.get_node_or_null("Site") as Node3D
	expect(site != null, "the sensor array scene is a child")
	expect(site != null and site.get_node_or_null("beacon") != null, "it carries its beacon anchor")
	expect(t.is_in_group(&"scan_target"), "in scan_target")
	expect(t.is_in_group(&"outside_sources"), "in outside_sources")
	expect_near(t.outside_db(), ScanTarget.PINGER_DB, 0.001)
	t.queue_free()


func test_beacon_light_sits_at_the_beacon_anchor() -> void:
	var t: ScanTarget = _target()
	var anchor: Marker3D = t.get_node("Site/beacon") as Marker3D
	var lights: Array[Node] = t.find_children("*", "OmniLight3D", false, false)
	expect(lights.size() == 1, "one beacon light (%d)" % lights.size())
	if lights.size() == 1:
		expect((lights[0] as Node3D).position.distance_to(anchor.position) < 0.01, "light at the anchor")
	t.queue_free()
