extends TestCase
## The seed decoration entries: each loads, names an existing scene, and fits at least one biome; rock meshes are
## deterministic per seed, inside the triangle budget and palette-coloured.

const IDS: Array[StringName] = [&"anemone", &"sea_star", &"crab", &"seaweed", &"rock_small", &"rock_medium", &"rock_large"]
const BIOMES: Array[StringName] = [&"reef", &"hard_ground", &"sediment_plain", &"mud_flat", &"vent_field"]


func test_entries_load_and_fit_a_biome() -> void:
	var reg: DecorationRegistry = DecorationRegistry.load_dir()
	for id: StringName in IDS:
		var def: DecorationDef = null
		for d: DecorationDef in reg.entries():
			if d.id == id:
				def = d
		expect(def != null, "registry lists %s" % id)
		if def == null:
			continue
		expect(def.scene != null, "%s has a scene" % id)
		var fits: bool = false
		for b: StringName in BIOMES:
			if def.fits(b, &"flat", 5.0, 10.0):
				fits = true
		expect(fits, "%s fits a biome" % id)


func test_abiotic_rocks_cover_the_three_biomes() -> void:
	for b: StringName in [&"sediment_plain", &"hard_ground", &"vent_field"]:
		var found: bool = false
		for d: DecorationDef in DecorationRegistry.load_dir().find(b, &"flat", 5.0, 100.0):
			if d.kind == DecorationDef.Kind.ABIOTIC_PROP:
				found = true
		expect(found, "an abiotic prop for %s" % b)


func test_rock_mesh_is_deterministic_and_seed_sensitive() -> void:
	var a: ArrayMesh = RockMesh.build(5, 2, 1.0, 0.25, 0.7)
	var b: ArrayMesh = RockMesh.build(5, 2, 1.0, 0.25, 0.7)
	var c: ArrayMesh = RockMesh.build(6, 2, 1.0, 0.25, 0.7)
	var va: PackedVector3Array = a.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	expect(va == b.surface_get_arrays(0)[Mesh.ARRAY_VERTEX], "same seed, same mesh")
	expect(va != c.surface_get_arrays(0)[Mesh.ARRAY_VERTEX], "different seed, different mesh")


func test_rock_scenes_stay_in_triangle_budget_with_palette_colour() -> void:
	var palette: Palette = Palette.main()
	for name: String in ["small", "medium", "large"]:
		var def: DecorationDef = load("res://assets/decorations/rock_%s.tres" % name) as DecorationDef
		var root: Node = def.scene.instantiate()
		var rock: RockMesh = root as RockMesh
		expect(rock != null and rock.mesh != null, "%s builds a mesh" % name)
		if rock == null or rock.mesh == null:
			root.free()
			continue
		var tris: int = RockMesh.triangle_count(rock.mesh)
		expect(tris > 0 and tris <= RockMesh.MAX_TRIANGLES, "%s has %d triangles" % [name, tris])
		var mat: WorldRoleMaterial = rock.material_override as WorldRoleMaterial
		expect(mat != null, "%s uses a world role material" % name)
		if mat != null:
			expect(palette.has(mat.swatch), "%s swatch %s is in the palette" % [name, mat.swatch])
		root.free()
