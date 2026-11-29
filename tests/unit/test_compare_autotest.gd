extends TestCase
## tools/compare_autotest.py keeps its checks: matching reports pass, diverged ones fail (#1123).
## Runs tests/compare_autotest_test.py, which feeds it synthetic logs.


func test_compare_autotest_script_tests() -> void:
	var out: Array = []
	var script: String = ProjectSettings.globalize_path("res://tests/compare_autotest_test.py")
	var rc: int = OS.execute("python3", [script], out, true)
	if rc == -1:
		expect(true, "python3 unavailable; skipped")
		return
	expect_eq(rc, 0, "compare_autotest tests: %s" % "".join(out))
