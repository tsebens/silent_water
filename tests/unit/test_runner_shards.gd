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
	expect_eq(TestShards.files_for_shard(files, 0, 2), PackedStringArray(["a", "c", "e"]), "shard 0")
	expect_eq(TestShards.files_for_shard(files, 1, 2), PackedStringArray(["b", "d"]), "shard 1")


func test_bad_shard_index_is_empty() -> void:
	var files: PackedStringArray = PackedStringArray(["a", "b"])
	expect_eq(TestShards.files_for_shard(files, 2, 2).size(), 0, "index out of range")
	expect_eq(TestShards.files_for_shard(files, 0, 0).size(), 0, "zero shards")
