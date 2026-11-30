class_name JunctionVault
extends Node3D
## Greybox vault of one junction of the seabed network, sized from its layout program
## (`assets/models/facilities/{field,trunk,hub}_junction/program.yaml`) and facing as the record says. Local frame:
## y up from the seabed, the front (bays, readout, hard dock) toward -z. It holds a [BreakerBay] per outgoing line,
## a [JunctionReadout], a [JunctionHum], and either a [JunctionDock] (hub, trunk) or a [LeadSocket] (field).
## Built by [NetworkSite], which seats it on the ground.

const BAY_SCENE: PackedScene = preload("res://src/network/breaker_bay.tscn")
const READOUT_SCENE: PackedScene = preload("res://src/network/junction_readout.tscn")
## Interactables are found on this physics layer.
const GRAB_LAYER: int = 2
const BAY_HEIGHT_M: float = 0.7
const BAY_SPACING_M: float = 0.5
const BAY_GRAB_M: float = 0.2

## Per size: footprint [half width x, half depth z], height proud of the seabed, depth sunk below it (from the programs).
const DIMENSIONS: Dictionary = {
	NetworkJunction.Size.FIELD: {"half": Vector2(2.0, 1.5), "proud": 1.4, "sunk": 0.8},
	NetworkJunction.Size.TRUNK: {"half": Vector2(3.0, 2.0), "proud": 1.6, "sunk": 1.0},
	NetworkJunction.Size.HUB: {"half": Vector2(5.0, 3.0), "proud": 2.0, "sunk": 1.2},
}

var junction: NetworkJunction = null
var readout: JunctionReadout = null
var hum: JunctionHum = null
var dock: JunctionDock = null
var socket: LeadSocket = null
var _bays: Dictionary = {}  # line id -> BreakerBay


## Footprint half extents (x, z) of a vault of [param size].
static func half_extents(size: int) -> Vector2:
	return (DIMENSIONS[size] as Dictionary)["half"] as Vector2


func build(j: NetworkJunction, system: Node, trunk: LockoutTrunk, material: Material) -> void:
	junction = j
	name = "Vault_%d" % j.id
	rotation.y = j.facing
	var d: Dictionary = DIMENSIONS[j.size] as Dictionary
	var half: Vector2 = d["half"] as Vector2
	var proud: float = d["proud"] as float
	var sunk: float = d["sunk"] as float
	var body: MeshInstance3D = MeshInstance3D.new()
	body.name = "Body"
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(half.x * 2.0, proud + sunk, half.y * 2.0)
	body.mesh = box
	body.position = Vector3(0.0, (proud - sunk) * 0.5, 0.0)
	body.material_override = material
	add_child(body)
	var front: float = -half.y - 0.03
	var n: int = j.line_ids.size()
	var step: float = minf(BAY_SPACING_M, (half.x * 2.0 - 0.6) / maxf(n, 1))
	for k: int in range(n):
		var bay: BreakerBay = BAY_SCENE.instantiate() as BreakerBay
		bay.name = "Bay_%d" % j.line_ids[k]
		bay.line_id = j.line_ids[k]
		bay.system = system
		bay.position = Vector3((k - (n - 1) * 0.5) * step, BAY_HEIGHT_M, front)
		_add_grab(bay)
		add_child(bay)
		_bays[j.line_ids[k]] = bay
	readout = READOUT_SCENE.instantiate() as JunctionReadout
	readout.name = "Readout"
	readout.junction_id = j.id
	readout.system = system
	readout.position = Vector3(0.0, proud - 0.3, front)
	readout.rotation.y = PI
	add_child(readout)
	hum = JunctionHum.new()
	hum.name = "Hum"
	hum.junction_id = j.id
	hum.system = system
	hum.position = Vector3(0.0, proud, 0.0)
	add_child(hum)
	if j.size == NetworkJunction.Size.FIELD:
		socket = LeadSocket.new()
		socket.name = "LeadSocket"
		socket.junction = j
		socket.position = Vector3(half.x + 0.05, BAY_HEIGHT_M, 0.0)
		add_child(socket)
	else:
		dock = JunctionDock.new()
		dock.name = "JunctionDock"
		dock.junction = j
		dock.network = system as NetworkSystem
		dock.trunk = trunk
		add_child(dock)


## A box on the interaction layer so the bay can be clicked.
func _add_grab(bay: BreakerBay) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Grab"
	body.collision_layer = GRAB_LAYER
	body.collision_mask = 0
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3.ONE * BAY_GRAB_M
	shape.shape = box
	body.add_child(shape)
	bay.add_child(body)


func bay(line_id: int) -> BreakerBay:
	return _bays.get(line_id) as BreakerBay


func bay_count() -> int:
	return _bays.size()


## Stand on the ground: y is the seabed height under the vault's centre.
func seat(ground: TerrainSite) -> void:
	position.y = ground.height_at(position.x, position.z)
