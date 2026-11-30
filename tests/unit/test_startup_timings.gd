extends TestCase


func test_table_rows_are_deltas_and_sum() -> void:
	var text: String = StartupTimings.format_table([["a", 100], ["b", 250], ["c", 260]], [["gen", 12.0]], 0)
	var lines: PackedStringArray = text.split("\n")
	expect(lines[1].contains("a") and lines[1].contains("100"))
	expect(lines[2].contains("b") and lines[2].contains("150"))
	expect(lines[3].contains("c") and lines[3].contains("10"))
	expect(lines[4].contains("TOTAL") and lines[4].contains("260"))
	expect(lines[5].contains("gen") and lines[5].contains("12"))


func test_marks_ordered_and_total_is_last_minus_origin() -> void:
	var text: String = StartupTimings.format_table([["x", 40], ["y", 90]], [], 10)
	expect(text.find("x") < text.find("y"))
	expect(text.contains("TOTAL") and text.contains("80"))


func test_inert_after_finish() -> void:
	StartupTimings.begin()
	expect(StartupTimings.is_active())
	StartupTimings.mark("one")
	StartupTimings.finish("two")
	expect(not StartupTimings.is_active())
	StartupTimings.mark("ignored")
	StartupTimings.detail("ignored", 1.0)
	expect(not StartupTimings.is_active())
	expect_eq(StartupTimings._marks.size(), 0)
	expect_eq(StartupTimings._details.size(), 0)
