extends TestCase
## The abiotic rock entries: each class loads through the registry, points at a library scene, and filters by biome
## and landform as the concept lists. Boulders and outcrops collide; gravel and cobbles do not.

const OLD: Array[String] = ["rock_small", "rock_medium"]
## The counts a x1 density would give in an 800 m square around the default start, DiveTerrain.DEFAULT_SEED (one tenth of
## the x10 placement). Re-baselined when the deepest ground moved to about 500 m (#1728): the terrain and its biome bands
## changed, so the old absolute counts no longer applied. Re-baselined again for the bounded shallow remap (#1659): the default
## start now sits on much shallower ground, which puts far more of the square in the cobble and gravel bands. Re-baselined a
## third time when reef began at 3 m (#1741): the shallow ground that was sediment is now reef, which has no cobbles or gravel.
## Re-baselined a fourth time when seed 31 gained a shallow bank (#2047): the bank changes the ground under the square.
## Re-baselined a fifth time for the natural shallows (#2311): the start sits on a shallow ramp, not a bank, with far more
## sediment (cobbles, gravel) under the square.
const BEFORE: Dictionary = {&"rock_boulders": 60, &"rock_cobbles": 1135, &"rock_gravel": 317, &"rock_gravel_mud": 16, &"rock_outcrops": 2}
## Allowed ratio (after / before / 10) per class. Dense classes land close to x10; the sparse ones (a handful of lattice
## points before) wander further, so their band is wide.
const RATIO_BAND: Dictionary = {&"rock_cobbles": Vector2(0.8, 1.2), &"rock_gravel": Vector2(0.8, 1.2), &"rock_boulders": Vector2(0.6, 1.8),
		&"rock_gravel_mud": Vector2(0.2, 2.0), &"rock_outcrops": Vector2(0.4, 3.5)}
const SQUARE: float = 800.0


func _def(id: StringName) -> DecorationDef:
	for d: DecorationDef in DecorationRegistry.load_dir().entries():
		if d.id == id:
			return d
	return null


func _check_scene(d: DecorationDef) -> void:
	expect(d.scene != null, "%s has a scene" % d.id)
	if d.scene != null:
		expect(d.scene.resource_path.begins_with("res://assets/decorations/rocks/"), "%s uses a library scene" % d.id)
	expect_eq(d.kind, DecorationDef.Kind.ABIOTIC_PROP, "%s is abiotic" % d.id)
	expect(d.density > 0.0 and d.scale_range.x > 0.0 and d.scale_range.y >= d.scale_range.x, "%s has density and scale" % d.id)


func test_gravel() -> void:
	var d: DecorationDef = _def(&"rock_gravel")
	expect(d != null, "rock_gravel registered")
	_check_scene(d)
	expect(d.fits(&"sediment_plain", &"flat", 2.0, 50.0))
	expect(d.fits(&"sediment_plain", &"footslope", 2.0, 50.0))
	expect(not d.fits(&"sediment_plain", &"peak", 2.0, 50.0))
	expect(not d.fits(&"hard_ground", &"flat", 2.0, 50.0))
	expect(not d.collides)
	var mud: DecorationDef = _def(&"rock_gravel_mud")
	expect(mud != null and mud.fits(&"mud_flat", &"flat", 2.0, 50.0), "gravel on mud flat")
	expect(mud.density < d.density, "mud flat gravel is sparser")
	expect(not mud.collides)


func test_cobbles() -> void:
	var d: DecorationDef = _def(&"rock_cobbles")
	expect(d != null, "rock_cobbles registered")
	_check_scene(d)
	expect(d.fits(&"sediment_plain", &"flat", 5.0, 50.0))
	expect(d.fits(&"hard_ground", &"ridge", 5.0, 50.0))
	expect(not d.fits(&"vent_field", &"flat", 5.0, 50.0))
	expect(not d.collides)


func test_boulders() -> void:
	var d: DecorationDef = _def(&"rock_boulders")
	expect(d != null, "rock_boulders registered")
	_check_scene(d)
	expect(d.fits(&"hard_ground", &"footslope", 30.0, 50.0))
	expect(d.fits(&"vent_field", &"footslope", 30.0, 50.0))
	expect(not d.fits(&"hard_ground", &"peak", 30.0, 50.0))
	expect(not d.fits(&"sediment_plain", &"footslope", 5.0, 50.0))
	expect(d.collides)
	expect(d.burial_depth > 0.0)


func test_outcrops() -> void:
	var d: DecorationDef = _def(&"rock_outcrops")
	expect(d != null, "rock_outcrops registered")
	_check_scene(d)
	for lf: StringName in [&"ridge", &"peak", &"shoulder", &"spur"]:
		expect(d.fits(&"hard_ground", lf, 30.0, 50.0), "outcrops on %s" % lf)
	expect(not d.fits(&"hard_ground", &"flat", 5.0, 50.0))
	expect(not d.fits(&"sediment_plain", &"ridge", 5.0, 50.0))
	expect(d.collides)


func test_placeholders_are_gone() -> void:
	for id: String in OLD:
		expect(_def(StringName(id)) == null, "%s removed" % id)
		expect(not FileAccess.file_exists("res://assets/decorations/%s.tres" % id))
	expect(not FileAccess.file_exists("res://src/terrain/decoration/rock_mesh.gd"))


func test_new_fields_default_to_old_behaviour() -> void:
	var d: DecorationDef = DecorationDef.new()
	expect_eq(d.burial_depth, 0.0)
	expect(d.align_to_normal)


func test_every_rock_class_lists_ten_variants() -> void:
	for id: StringName in [&"rock_gravel", &"rock_gravel_mud", &"rock_cobbles", &"rock_boulders", &"rock_outcrops"]:
		var d: DecorationDef = _def(id)
		expect_eq(d.scene_count(), 10, "%s draws from ten scenes" % id)
		var seen: Dictionary = {}
		for i: int in range(d.scene_count()):
			var s: PackedScene = d.scene_at(i)
			expect(s != null, "%s variant %d loads" % [id, i])
			if s != null:
				seen[s.resource_path] = true
		expect_eq(seen.size(), 10, "%s variants are distinct" % id)


## The placements of every rock class in the 800 m square around the default start.
func _placed() -> Array[Decorator.Placed]:
	var was: bool = DiveTerrain.with_network
	DiveTerrain.with_network = false
	var out: TerrainOutput = DiveTerrain.output(DiveTerrain.DEFAULT_SEED)
	DiveTerrain.with_network = was
	var rect: Rect2 = Rect2(out.start.x - SQUARE * 0.5, out.start.z - SQUARE * 0.5, SQUARE, SQUARE)
	return Decorator.place(out, DecorationRegistry.load_dir(), rect)


## Largest side of the placed rock's world-space bounding box, metres.
func _world_size(p: Decorator.Placed) -> float:
	var root: Node = p.def.scene_at(p.variant).instantiate()
	var size: float = 0.0
	var xf: Transform3D = Transform3D(p.transform.basis, Vector3.ZERO)
	for m: Node in root.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = xf * (m as MeshInstance3D).mesh.get_aabb()
		size = maxf(size, maxf(box.size.x, maxf(box.size.y, box.size.z)))
	root.free()
	return size


func test_densities_are_ten_times_today() -> void:
	var counts: Dictionary = {}
	for p: Decorator.Placed in _placed():
		counts[p.def.id] = int(counts.get(p.def.id, 0)) + 1
	for id: StringName in BEFORE:
		var ratio: float = float(counts.get(id, 0)) / (10.0 * float(BEFORE[id]))
		var band: Vector2 = RATIO_BAND[id]
		expect(ratio >= band.x and ratio <= band.y, "%s: %d placed, %.2f of x10 today (allowed %.1f to %.1f)" % [id, counts.get(id, 0), ratio, band.x, band.y])


func test_large_rocks_are_present_and_sized() -> void:
	var big: int = 0
	var mid: int = 0
	for p: Decorator.Placed in _placed():
		if p.def.id != &"rock_large":
			continue
		var s: float = _world_size(p)
		if s >= 8.0:
			big += 1
		elif s >= 6.0:
			mid += 1
	expect(big >= 3, "at least three large rocks of 8 m or more (%d)" % big)
	expect(mid > big, "6 to 8 m rocks (%d) are more common than 8 m or more (%d)" % [mid, big])


func test_large_entry_collides_and_reaches_the_fog() -> void:
	var d: DecorationDef = _def(&"rock_large")
	expect(d != null, "rock_large registered")
	expect(d.collides)
	expect(d.draw_radius >= TerrainSite.new().fog_distance, "drawn out to the fog distance")
	expect(d.scale_power > 1.0, "power-law scale")
	expect_eq(d.scene_count(), 10)


func test_large_rock_has_a_fitted_collision_body() -> void:
	var cache: Dictionary = {}
	var list: Array[Decorator.Placed] = []
	for p: Decorator.Placed in _placed():
		if p.def.id == &"rock_large":
			list.append(p)
			if list.size() == 3:
				break
	expect_eq(list.size(), 3)
	var t: DecoratorTile = DecoratorTile.new()
	t.build(list, cache)
	expect(t.body != null and t.body.get_child_count() == 3, "one collision shape per placed large rock")
	for c: Node in t.body.get_children():
		var cs: CollisionShape3D = c as CollisionShape3D
		expect(cs.shape is ConvexPolygonShape3D, "fitted convex shape")
	t.free()


func test_placement_is_identical_across_runs() -> void:
	var a: Array[Decorator.Placed] = _placed()
	var b: Array[Decorator.Placed] = _placed()
	expect_eq(a.size(), b.size())
	for i: int in range(mini(a.size(), b.size())):
		if a[i].def.id != b[i].def.id or a[i].transform != b[i].transform or a[i].variant != b[i].variant:
			expect(false, "placement %d differs" % i)
			return
