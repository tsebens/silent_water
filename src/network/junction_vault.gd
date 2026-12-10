class_name JunctionVault
extends Node3D
## One junction of the seabed network: an instance of its size's facility scene
## (`assets/models/facilities/{field,trunk,hub}_junction/`), turned to the facing the record gives it, with the
## network's working parts placed on the scene's anchors:
## - a [BreakerBay] per outgoing line in a row inside the `breaker_bay` hatch, ordered like the glands;
## - the [JunctionReadout] on `readout`, the [JunctionHum] on `vault`;
## - a [JunctionDock] (trunk, hub, a plain node: the scene's `sub_dock` anchor is where the sub settles) or a
##   [LeadSocket] on `lead_socket` (field);
## - a [JunctionLamp] on the scene's `Lamp`, where it has one (a power plant's stack band);
## - the mast's strobe on `beacon` is part of the scene.
## The scene's exterior carries a collision box (or the scene's own `Collision` body) so the sub and divers cannot pass
## through. Built by [NetworkSite],
## which seats it on the ground. The scene carries no cables or route markers: the site lays those.

const BAY_SCENE: PackedScene = preload("res://src/network/breaker_bay.tscn")
const READOUT_SCENE: PackedScene = preload("res://src/network/junction_readout.tscn")
## Scene per [enum NetworkJunction.Size].
const SCENES: Array[PackedScene] = [
	preload("res://assets/models/facilities/field_junction/field_junction.tscn"),
	preload("res://assets/models/facilities/trunk_junction/trunk_junction.tscn"),
	preload("res://assets/models/facilities/hub_junction/hub_junction.tscn"),
	preload("res://assets/models/facilities/power_plant/power_plant.tscn"),
]
## Interactables are found on this physics layer.
const GRAB_LAYER: int = 2
## The world's solid layer, shared with the terrain ([constant TerrainTile.LAYER_EXTERIOR]).
const WORLD_LAYER: int = 1 << 3
## Width of the hatch the breakers sit in, and the widest step between two of them (m).
const HATCH_WIDTH_M: float = 0.8
const BAY_SPACING_M: float = 0.5
const BAY_GRAB_M: float = 0.2
## How far in front of the hatch face the switches sit (m, toward the vault's front, -z).
const BAY_PROUD_M: float = 0.05

var junction: NetworkJunction = null
## The instanced facility scene.
var scene: Node3D = null
var readout: JunctionReadout = null
var hum: JunctionHum = null
## The scene's `Lamp`, lit while the junction has power (a power plant's stack band); null where it has none.
var lamp: JunctionLamp = null
var dock: JunctionDock = null
var socket: LeadSocket = null
var body: StaticBody3D = null
var _bays: Dictionary = {}  # line id -> BreakerBay


func build(j: NetworkJunction, system: Node, trunk: LockoutTrunk) -> void:
	junction = j
	name = "Vault_%d" % j.id
	rotation.y = j.facing
	scene = SCENES[j.size].instantiate() as Node3D
	scene.name = "Scene"
	add_child(scene)
	_show_plugs(j)
	_add_body()
	var hatch: Vector3 = anchor(&"breaker_bay").position
	var n: int = j.line_ids.size()
	var step: float = minf(BAY_SPACING_M, HATCH_WIDTH_M / maxf(n, 1))
	# Gland order: the line on gland g sits g-th from the left; the feed gland's line is first.
	var order: Array[int] = []
	for k: int in range(n):
		order.append(k)
	order.sort_custom(func(a: int, b: int) -> bool: return _gland_of(j, a) < _gland_of(j, b))
	for slot: int in range(n):
		var k: int = order[slot]
		var bay: BreakerBay = BAY_SCENE.instantiate() as BreakerBay
		bay.name = "Bay_%d" % j.line_ids[k]
		bay.line_id = j.line_ids[k]
		bay.system = system
		bay.position = Vector3(hatch.x + (slot - (n - 1) * 0.5) * step, hatch.y, hatch.z - BAY_PROUD_M)
		_add_grab(bay, minf(BAY_GRAB_M, step))
		add_child(bay)
		_bays[j.line_ids[k]] = bay
	readout = READOUT_SCENE.instantiate() as JunctionReadout
	readout.name = "Readout"
	readout.junction_id = j.id
	readout.system = system
	readout.position = anchor(&"readout").position + Vector3(0.0, 0.0, -BAY_PROUD_M)
	readout.rotation.y = PI
	add_child(readout)
	hum = JunctionHum.new()
	hum.name = "Hum"
	hum.junction_id = j.id
	hum.system = system
	hum.position = anchor(&"vault").position
	add_child(hum)
	var lamp_node: Node3D = scene.get_node_or_null(^"Lamp") as Node3D
	if lamp_node != null:
		lamp = JunctionLamp.new()
		lamp.name = "Lamp"
		lamp.junction_id = j.id
		lamp.system = system
		lamp.lamp = lamp_node
		add_child(lamp)
	if j.size == NetworkJunction.Size.FIELD:
		socket = LeadSocket.new()
		socket.name = "LeadSocket"
		socket.junction = j
		socket.position = anchor(&"lead_socket").position
		add_child(socket)
	else:
		dock = JunctionDock.new()
		dock.name = "JunctionDock"
		dock.junction = j
		dock.network = system as NetworkSystem
		dock.trunk = trunk
		add_child(dock)


## A gland holds a cable's plug only where a line enters it: the plug is part of the cable's end, so a spare gland is
## left open.
func _show_plugs(j: NetworkJunction) -> void:
	var used: Dictionary = {}
	for k: int in range(j.line_ids.size()):
		used[_gland_of(j, k)] = true
	for g: int in range(GlandTable.count(j.size)):
		var plug: Node3D = scene.get_node_or_null(NodePath(String(GlandTable.NAMES[j.size][g]) + "/Plug")) as Node3D
		if plug != null:
			plug.visible = used.has(g)


## Gland index of the line at [param k] in the junction's line list (the list order when the record has none).
static func _gland_of(j: NetworkJunction, k: int) -> int:
	return j.gland_ids[k] if k < j.gland_ids.size() else k


## The scene's anchor [param anchor_name], in the vault's frame (the scene sits at the vault's origin).
func anchor(anchor_name: StringName) -> Marker3D:
	return scene.get_node(NodePath(String(anchor_name))) as Marker3D


## The scene's own `Collision` body where it has one (a power plant: a box per massing element), else a box round
## the exterior's mesh, on the world layer.
func _add_body() -> void:
	var own: StaticBody3D = scene.get_node_or_null(^"Collision") as StaticBody3D
	if own != null:
		body = own
		body.collision_layer = WORLD_LAYER
		body.collision_mask = 0
		return
	var box: AABB = _mesh_bounds(scene.get_node("Exterior"), Transform3D.IDENTITY)
	body = StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = WORLD_LAYER
	body.collision_mask = 0
	var shape: CollisionShape3D = CollisionShape3D.new()
	var bs: BoxShape3D = BoxShape3D.new()
	bs.size = box.size
	shape.shape = bs
	shape.position = box.get_center()
	body.add_child(shape)
	add_child(body)


static func _mesh_bounds(n: Node, to_root: Transform3D) -> AABB:
	var out: AABB = AABB()
	var first: bool = true
	var stack: Array = [[n, to_root]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var node: Node = item[0]
		var t: Transform3D = item[1]
		var n3: Node3D = node as Node3D
		if n3 != null and node != n:
			t = t * n3.transform
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi != null and mi.mesh != null:
			var b: AABB = t * mi.mesh.get_aabb()
			out = b if first else out.merge(b)
			first = false
		for c: Node in node.get_children():
			stack.append([c, t])
	return out


## A box on the interaction layer so the bay can be clicked.
func _add_grab(bay: BreakerBay, size: float) -> void:
	var grab: StaticBody3D = StaticBody3D.new()
	grab.name = "Grab"
	grab.collision_layer = GRAB_LAYER
	grab.collision_mask = 0
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3.ONE * size
	shape.shape = box
	grab.add_child(shape)
	bay.add_child(grab)


func bay(line_id: int) -> BreakerBay:
	return _bays.get(line_id) as BreakerBay


func bay_count() -> int:
	return _bays.size()


## Stand on the ground: y is the seabed height under the vault's centre.
func seat(ground: TerrainSite) -> void:
	position.y = ground.height_at(position.x, position.z)
