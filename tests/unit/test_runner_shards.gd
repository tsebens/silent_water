extends TestCase
## Every test file lands in exactly one shard, for any shard count.


func test_every_file_in_exactly_one_shard() -> void:
	var files: PackedStringArray = TestShards.find_test_files("res://tests/unit")
	expect(files.size() > 0, "found test files")
	for n: int in range(1, 7):
		var union: PackedStringArray = PackedStringArray()
		for s: int in range(n):
			union.append_array(TestShards.files_for_shard(files, s, n))
		union.sort()
		expect_eq(union, files, "union of %d shards equals the full sorted list" % n)
		expect_eq(TestShards.coverage_error(files, n), "", "no coverage error for %d shards" % n)


func test_single_shard_is_everything() -> void:
	var files: PackedStringArray = PackedStringArray(["a", "b", "c"])
	expect_eq(TestShards.files_for_shard(files, 0, 1), files, "one shard runs all")


func test_split_is_deterministic_and_balanced() -> void:
	var files: PackedStringArray = PackedStringArray(["a", "b", "c", "d", "e"])
	var none: Dictionary = {"zz": 1.0}  # no file weighed: all equal
	expect_eq(TestShards.files_for_shard(files, 0, 2, none), PackedStringArray(["a", "c", "e"]), "shard 0")
	expect_eq(TestShards.files_for_shard(files, 1, 2, none), PackedStringArray(["b", "d"]), "shard 1")


func test_heavy_files_are_spread_and_balanced() -> void:
	var files: PackedStringArray = PackedStringArray(["a", "b", "c", "d", "e", "f"])
	var w: Dictionary = {"b": 100.0, "e": 90.0, "a": 10.0}
	var s0: PackedStringArray = TestShards.files_for_shard(files, 0, 2, w)
	var s1: PackedStringArray = TestShards.files_for_shard(files, 1, 2, w)
	# b (100) to 0; e (90) to 1; a (10) to 1, now 100 each; then c, d, f alternate from the lower shard.
	expect_eq(s0, PackedStringArray(["b", "c", "f"]), "the heaviest, then light files where it is lightest")
	expect_eq(s1, PackedStringArray(["a", "d", "e"]), "the next heaviest with the rest")
	var more: PackedStringArray = PackedStringArray(["a", "aa", "b", "c", "d", "e", "f"])
	expect(TestShards.files_for_shard(more, 0, 2, w).has("b") and TestShards.files_for_shard(more, 1, 2, w).has("e"),
			"a new light file moves neither heavy one")


func test_measured_shards_are_within_a_fifth_of_each_other() -> void:
	var files: PackedStringArray = TestShards.find_test_files("res://tests/unit")
	var w: Dictionary = TestShards.measured_weights()
	expect(not w.is_empty(), "the measured table loads")
	var lo: float = INF
	var hi: float = 0.0
	for s: int in 4:
		var t: float = 0.0
		for f: String in TestShards.files_for_shard(files, s, 4):
			t += TestShards.weight_of(f, w)
		lo = minf(lo, t)
		hi = maxf(hi, t)
	expect(hi <= lo * 1.2, "four shards: %.0f s to %.0f s" % [lo, hi])


func test_bad_shard_index_is_empty() -> void:
	var files: PackedStringArray = PackedStringArray(["a", "b"])
	expect_eq(TestShards.files_for_shard(files, 2, 2).size(), 0, "index out of range")
	expect_eq(TestShards.files_for_shard(files, 0, 0).size(), 0, "zero shards")
