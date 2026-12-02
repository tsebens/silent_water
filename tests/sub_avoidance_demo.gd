class_name SubAvoidanceDemo
extends Node3D
## Demo for swimmers avoiding the sub (#1849): a herring school, a sea turtle and a sailfish, and a shark, with a
## scripted sub driving through them along +X. Open tests/sub_avoidance_demo.tscn and play it, or see
## tests/sub_avoidance_shot.tscn for the frames. Nothing here is replicated; it is a fixture.

const SUB_START: Vector3 = Vector3(-60.0, 0.0, 0.0)
const SUB_SPEED: float = 4.0  ## m/s along +X
const SEED: int = 17

## When false the demo advances only through [method advance], so tests and shots control time.
var auto_run: bool = true
var elapsed: float = 0.0
var frame: SubFrame
var school: SchoolSpawner
var shark: SharkSpawner
var swimmers: Array[Node3D] = []
var sub_mesh: Node3D


func _ready() -> void:
	frame = SubFrame.new()
	frame.name = "SubFrame"
	frame.add_to_group(&"sub_frame")
	add_child(frame)
	school = SchoolSpawner.new()
	school.name = "SchoolSpawner"
	school.setup(_def(&"demo_school", 24, 30.0), SEED)
	add_child(school)
	shark = SharkSpawner.new()
	shark.name = "SharkSpawner"
	shark.setup(_def(&"demo_shark", 1, 30.0), SEED)
	shark.position = Vector3(0.0, 0.0, 6.0)
	add_child(shark)
	var turtle: SeaTurtleSpawner = SeaTurtleSpawner.new()
	turtle.name = "SeaTurtleSpawner"
	turtle.setup(_def(&"demo_turtle", 2, 20.0), SEED)
	turtle.position = Vector3(10.0, 0.0, -12.0)
	add_child(turtle)
	swimmers.append(turtle)
	var sail: SailfishSpawner = SailfishSpawner.new()
	sail.name = "SailfishSpawner"
	sail.setup(_def(&"demo_sailfish", 2, 25.0), SEED)
	sail.position = Vector3(-10.0, 0.0, 12.0)
	add_child(sail)
	swimmers.append(sail)
	_build_sub_marker()
	set_process(auto_run)
	_pose_sub()


func _process(delta: float) -> void:
	advance(delta)


## Moves the sub for the new time and steps every spawner by [param delta] seconds.
func advance(delta: float) -> void:
	elapsed += delta
	_pose_sub()
	school.school._process(delta)
	shark.step(delta)
	for s: Node3D in swimmers:
		s.call("step", delta)


## The sub's world position at [param t] seconds.
func sub_position_at(t: float) -> Vector3:
	return SUB_START + Vector3.RIGHT * SUB_SPEED * t


func _pose_sub() -> void:
	var xf: Transform3D = Transform3D(Basis(Vector3.UP, PI * 0.5), sub_position_at(elapsed))
	frame.set_pose(xf, Vector3.RIGHT * SUB_SPEED)
	if sub_mesh != null:
		sub_mesh.transform = xf


func _build_sub_marker() -> void:
	var obstacle: SubObstacle = SubObstacle.new()
	var cap: CapsuleMesh = CapsuleMesh.new()
	cap.radius = obstacle.hull_radius
	cap.height = obstacle.hull_half_length * 2.0 + obstacle.hull_radius * 2.0
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Palette.main().color(&"env_teal")
	mat.albedo_color.a = 0.5
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cap.material = mat
	var body: MeshInstance3D = MeshInstance3D.new()
	body.name = "SubMarker"
	body.mesh = cap
	# The capsule's axis is Y; turn it onto the hull's local Z.
	var holder: Node3D = Node3D.new()
	holder.name = "SubBody"
	add_child(holder)
	holder.add_child(body)
	body.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	sub_mesh = holder


func _def(id: StringName, count: int, roam: float) -> SpawnerDef:
	var d: SpawnerDef = SpawnerDef.new()
	d.id = id
	d.biomes = [&"reef"]
	d.creature_count = count
	d.roam_radius = roam
	return d
