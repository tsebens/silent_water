class_name SchoolLab
extends Node3D
## Lab scene: the default school circles its noisy guide, with a panel for live tuning.
## `tests/school_capture.gd` renders review frames from it (side and from above).
## The school runs on its own copy of the tuning, so the panel never edits the saved resource.

@onready var school: School = $School
@onready var guide_marker: MeshInstance3D = $GuideMarker
var panel: SchoolLabPanel = null


func _ready() -> void:
	school.tuning = school.tuning.duplicate() as SchoolTuning
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.25
	sphere.height = 0.5
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Palette.main().color(&"light_marker")
	sphere.material = mat
	guide_marker.mesh = sphere
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	panel = SchoolLabPanel.new()
	layer.add_child(panel)
	panel.setup(school)
	_place_camera()
	_update_marker()


func _process(_delta: float) -> void:
	_update_marker()


func guide_position() -> Vector3:
	return SchoolSim.guide_position(school.state, school.tuning) if school.state != null else Vector3.ZERO


func _update_marker() -> void:
	guide_marker.global_position = guide_position()


func _place_camera() -> void:
	var cam: Camera3D = $Camera3D
	var t: SchoolTuning = school.tuning
	cam.position = t.circle_centre + Vector3(0.0, t.circle_radius * 1.6, t.circle_radius * 1.4)
	cam.look_at(t.circle_centre, Vector3.UP)
