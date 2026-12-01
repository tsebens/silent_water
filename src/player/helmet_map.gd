class_name HelmetMap
extends Node3D
## The helmet display's small map: a compact [HoloMap] centred on the diver's
## world position (the player mapped through [SubFrame]), with its own zoom and
## heading-up setting. It runs from the suit, not the DISPLAYS circuit, and is
## shown only while the helmet display is.

@export var player_path: NodePath = ^"../../../.."
## World metres per display metre.
@export var meters_per_unit: float = 120.0
@export var heading_up: bool = false
@export var clip_radius: float = 0.04

var holo: HoloMap

var _player: Node3D
var _sub_frame: SubFrame


## World position of the diver: the player's sub-local position through the sub frame.
func diver_world() -> Vector3:
	if _sub_frame == null:
		_sub_frame = get_tree().get_first_node_in_group(&"sub_frame") as SubFrame
	if _player == null or _sub_frame == null:
		return Vector3.ZERO
	return _sub_frame.sub_to_world(_player.position)


func _ready() -> void:
	_player = get_node_or_null(player_path) as Node3D
	_sub_frame = get_tree().get_first_node_in_group(&"sub_frame") as SubFrame
	holo = HoloMap.new()
	holo.name = "Map"
	holo.uses_display_power = false
	holo.follow_sub = false
	holo.heading_up = heading_up
	holo.meters_per_unit = meters_per_unit
	holo.clip_rx = clip_radius
	holo.clip_rz = clip_radius
	holo.height = 0.01
	holo.marker_size = 0.01
	holo.follow_world = diver_world
	if _sub_frame != null:
		holo.game = _sub_frame.get_parent() as Game
	add_child(holo)
