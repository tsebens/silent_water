extends Node
## Headless test entry point:
##   godot --headless --path . res://tests/test_runner.tscn [-- --only <name>[,<name>...]]
##       [--shard <i> --shards <n>]   run only shard i (0-based) of n; src check runs in shard 0
##       [--list-shards <n>]          print each shard's files, fail unless they cover the set exactly
## 1. Loads every script under res://src to catch parse errors.
## 2. Runs every `test_*.gd` under res://tests/unit.
## Exits with code 1 on any failure.

const SRC_DIR: String = "res://src"
const UNIT_DIR: String = "res://tests/unit"


func _ready() -> void:
	var list_n: int = _int_arg("--list-shards", 0)
	if list_n > 0:
		get_tree().quit(_list_shards(list_n))
		return
	DiveTerrain.with_network = false
	DiveTerrain.cache_enabled = false
	var failures: int = 0
	if _shard_index() == 0:
		failures += _check_scripts(SRC_DIR)
	failures += await _run_unit_tests(UNIT_DIR)
	if failures == 0:
		print("ALL TESTS PASSED")
	else:
		printerr("%d FAILURE(S)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _check_scripts(dir: String) -> int:
	var failures: int = 0
	for path: String in _find_files(dir, ".gd"):
		var script: GDScript = load(path) as GDScript
		if script == null or not script.can_instantiate():
			printerr("PARSE FAIL %s" % path)
			failures += 1
	return failures


func _run_unit_tests(dir: String) -> int:
	var failures: int = 0
	var passed: int = 0
	var timings: Array[Dictionary] = []
	var files: PackedStringArray = TestShards.find_test_files(dir)
	files = TestShards.files_for_shard(files, _shard_index(), _shard_count())
	for path: String in files:
		var file_start: int = Time.get_ticks_msec()
		var children_before: Array[Node] = get_children()
		if not _matches_only(path.get_file(), _only_filter()):
			continue
		var script: GDScript = load(path) as GDScript
		if script == null or not script.can_instantiate():
			printerr("PARSE FAIL %s" % path)
			failures += 1
			continue
		var case: TestCase = script.new() as TestCase
		if case == null:
			printerr("NOT A TestCase %s" % path)
			failures += 1
			continue
		case.runner = self
		for method: Dictionary in script.get_script_method_list():
			var name: String = method["name"]
			if not name.begins_with("test_"):
				continue
			case._current = "%s::%s" % [path.get_file(), name]
			var before: int = case._failures.size()
			case.before_each()
			await case.call(name)
			case.after_each()
			if case._failures.size() == before:
				passed += 1
			else:
				for i: int in range(before, case._failures.size()):
					printerr("FAIL " + case._failures[i])
				failures += 1
		# A file's leftovers (fake sources, scenes) must not outlive it: sharding changes which file runs next,
		# and a leaked node in a shared group (e.g. sub_readouts) would answer a later file's lookups.
		for child: Node in get_children():
			if not children_before.has(child):
				child.free()
		timings.append({"file": path.get_file(), "ms": Time.get_ticks_msec() - file_start})
	print("%d test(s) passed" % passed)
	_print_timings(timings)
	return failures


func _print_timings(timings: Array[Dictionary]) -> void:
	if timings.is_empty():
		return
	for t: Dictionary in timings:
		print("TIME %6d ms  %s" % [t["ms"], t["file"]])
	var sorted: Array[Dictionary] = timings.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["ms"] > b["ms"])
	print("Ten slowest test files:")
	for i: int in range(mini(10, sorted.size())):
		print("  %6d ms  %s" % [sorted[i]["ms"], sorted[i]["file"]])


## Prints each shard's files; returns 1 unless the shards cover the set exactly.
func _list_shards(n: int) -> int:
	var files: PackedStringArray = TestShards.find_test_files(UNIT_DIR)
	for s: int in range(n):
		var part: PackedStringArray = TestShards.files_for_shard(files, s, n)
		print("shard %d/%d (%d files):" % [s, n, part.size()])
		for f: String in part:
			print("  " + f)
	var err: String = TestShards.coverage_error(files, n)
	if err != "":
		printerr("SHARD COVERAGE FAIL: " + err)
		return 1
	print("SHARD COVERAGE OK: %d files in %d shards" % [files.size(), n])
	return 0


func _int_arg(flag: String, default: int) -> int:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = args.find(flag)
	if i != -1 and i + 1 < args.size() and args[i + 1].is_valid_int():
		return args[i + 1].to_int()
	return default


func _shard_index() -> int:
	return _int_arg("--shard", 0)


func _shard_count() -> int:
	return maxi(1, _int_arg("--shards", 1))


## `-- --only <substring>[,<substring>...]` runs just the matching test files.
func _only_filter() -> String:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = args.find("--only")
	return args[i + 1] if i != -1 and i + 1 < args.size() else ""


## True when `file_name` contains any comma-separated term of `filter`; an empty filter matches all.
static func _matches_only(file_name: String, filter: String) -> bool:
	if filter == "":
		return true
	for term: String in filter.split(",", false):
		if file_name.contains(term.strip_edges()):
			return true
	return false


func _find_files(dir: String, ext: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var d: DirAccess = DirAccess.open(dir)
	if d == null:
		return out
	for sub: String in d.get_directories():
		out.append_array(_find_files(dir.path_join(sub), ext))
	for f: String in d.get_files():
		if f.ends_with(ext):
			out.append(dir.path_join(f))
	out.sort()
	return out
