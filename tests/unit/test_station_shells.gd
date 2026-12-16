extends TestCase
## The shell library (M32.7, #2324): a shell's record (`tools/structure_kit/shells.py`) into a [StructureDef], the
## measured interior envelope, and the shells in the structure library.

const LIBRARY: StructureLibrary = preload("res://assets/station_gen/library.tres")
const Shells: GDScript = preload("res://tools/station_shells.gd")


## A record as `shells.py build` writes it: a 22 x 18 m habitat with a 0.5 m wall.
func _record() -> Dictionary:
	return {
		"id": "habitat_test", "kind": "habitat", "size_cells": [44, 36], "levels": 2, "support": "ground",
		"overhang_cells": 0, "stilt_max_m": 6.0, "site_tags": ["flat", "sheltered"], "interior": [1, 1, 42, 34],
		"level_height_m": 2.9,
		"sockets": [
			{"id": "east", "kind": "tunnel", "cell": [44, 18], "facing": 1, "level": 0},
			{"id": "west", "kind": "tunnel", "cell": [0, 18], "facing": 3, "level": 0},
			{"id": "north", "kind": "tunnel", "cell": [22, 36], "facing": 2, "level": 0},
			{"id": "slot0_0", "kind": "window", "cell": [37, 0], "facing": 0, "level": 0},
		],
	}


func test_a_record_becomes_a_sound_definition() -> void:
	var d: StructureDef = Shells.from_record(_record(), "")
	expect_eq(d.id, &"habitat_test")
	expect_eq(d.size_cells, Vector2i(44, 36))
	expect_eq(d.levels, 2)
	expect_eq(d.interior_rect(), Rect2i(1, 1, 42, 34))
	expect_eq(d.interior_cells(), Vector2i(42, 34))
	expect_near(d.level_height_m, 2.9)
	expect_eq(d.site_tags, [&"flat", &"sheltered"] as Array[StringName])
	expect_eq(d.sockets.size(), 4)
	expect_eq(d.sockets_of(&"tunnel").size(), 3)
	expect_eq(d.problems(), PackedStringArray())


func test_without_an_interior_the_wall_gives_it() -> void:
	var d: StructureDef = StructureDef.new()
	d.size_cells = Vector2i(30, 20)
	d.wall_cells = 2
	expect_eq(d.interior_rect(), Rect2i(2, 2, 26, 16))
	d.interior = Rect2i(1, 3, 28, 15)
	expect_eq(d.interior_rect(), Rect2i(1, 3, 28, 15))


func test_an_interior_outside_the_footprint_is_a_problem() -> void:
	var r: Dictionary = _record()
	r["interior"] = [1, 1, 44, 34]
	var d: StructureDef = Shells.from_record(r, "")
	expect(Array(d.problems()).any(func(p: String) -> bool: return p.contains("outside the footprint")))


## A measured interior equal to the wall's gives the same arrangement: the ports are counted from its corner.
func test_a_measured_interior_places_rooms_as_the_wall_did() -> void:
	for s: StructureDef in LIBRARY.structures:
		if s.layouts.is_empty() or s.interior.has_area():
			continue
		var t: LayoutTemplate = LIBRARY.layout(s.layouts[0])
		var copy: StructureDef = s.duplicate(true) as StructureDef
		copy.interior = s.interior_rect()
		copy.wall_cells = 0
		var a: LayoutFit.Arrangement = LayoutFit.arrange(t, s)
		var b: LayoutFit.Arrangement = LayoutFit.arrange(t, copy)
		expect(a.ok() and b.ok(), "%s fits %s both ways" % [s.id, t.id])
		expect_eq(b.rects, a.rects, "%s: same rooms" % s.id)
		return
	expect(false, "no footprint-only structure with a layout to compare")


func test_the_habitat_record_fits_the_habitat_templates() -> void:
	var d: StructureDef = Shells.from_record(_record(), "")
	for id: StringName in [&"habitat_two_shift", &"habitat_two_shift_mirror"]:
		expect_eq(LayoutFit.fits(LIBRARY.layout(id), d), PackedStringArray(), "%s fits" % id)


func test_every_shell_in_the_library_has_its_model_and_envelope() -> void:
	for s: StructureDef in LIBRARY.structures:
		if s.model == "":
			continue
		expect(ResourceLoader.exists(s.model), "%s: model %s" % [s.id, s.model])
		expect(s.interior.has_area(), "%s: a shell carries its measured interior" % s.id)
		expect(s.level_height_m >= LayoutGates.HEADROOM_M, "%s: headroom" % s.id)
