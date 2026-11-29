class_name DemoStage
extends Node3D
## Plain review stage for asset demos: neutral background, even light and a faint grid on the floor at Y=0.
## Colours come from the palette.

@export var grid_half_cells: int = 20
@export var cell_size: float = 0.5


func _ready() -> void:
	var env: Environment = ($WorldEnvironment as WorldEnvironment).environment
	env.background_color = Palette.main().color(&"sub_grey_dark")
	env.ambient_light_color = Palette.main().color(&"light_work_white")
	add_child(_build_grid())


func _build_grid() -> MeshInstance3D:
	var extent: float = float(grid_half_cells) * cell_size
	var verts: PackedVector3Array = PackedVector3Array()
	for i: int in range(-grid_half_cells, grid_half_cells + 1):
		var d: float = float(i) * cell_size
		verts.append_array([Vector3(d, 0.0, -extent), Vector3(d, 0.0, extent),
			Vector3(-extent, 0.0, d), Vector3(extent, 0.0, d)])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Palette.main().color(&"sub_grey")
	mat.albedo_color.a = 0.35
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.surface_set_material(0, mat)
	var grid: MeshInstance3D = MeshInstance3D.new()
	grid.name = "Grid"
	grid.mesh = mesh
	return grid
