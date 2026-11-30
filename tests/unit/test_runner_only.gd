extends TestCase
## The test runner's `--only` filter accepts one substring or a comma list; check.sh `ONLY=` passes it on.

const Runner: GDScript = preload("res://tests/test_runner.gd")


func test_empty_filter_matches_everything() -> void:
	expect(Runner._matches_only("test_a.gd", ""), "empty filter matches")


func test_single_substring() -> void:
	expect(Runner._matches_only("test_sub_hull.gd", "hull"), "substring matches")
	expect(not Runner._matches_only("test_sub_hull.gd", "pump"), "other substring does not")


func test_comma_list() -> void:
	expect(Runner._matches_only("test_a.gd", "test_a.gd,test_b.gd"), "first term")
	expect(Runner._matches_only("test_b.gd", "test_a.gd,test_b.gd"), "second term")
	expect(not Runner._matches_only("test_c.gd", "test_a.gd,test_b.gd"), "unlisted file")


func test_stray_commas_and_spaces_are_ignored() -> void:
	expect(Runner._matches_only("test_b.gd", "test_a.gd, test_b.gd,"), "spaces trimmed")
	expect(not Runner._matches_only("test_c.gd", ",,"), "empty terms match nothing")
