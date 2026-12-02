class_name HelmetDisplay
extends Node3D
## Small in-world screen on the inside of the helmet, a child of the camera so it
## moves exactly with the look. Shown only while a [DiveSuit] is worn and the
## tracked camera is the one rendering, like [DiveSuitView]. Reads the suit
## tank's level (no CO2); laid out with room for more metrics.

@export var camera_path: NodePath = ^".."
@export var player_path: NodePath = ^"../../.."
## Text colours: palette swatches.
@export var text_swatch: StringName = &"light_ok"
@export var low_swatch: StringName = &"light_warn"
@export var critical_swatch: StringName = &"light_alarm"

## Last applied O2 fraction (0 to 1) and warning level, for tests and tuning.
var o2: float = 0.0
var warning: int = DiveSuitModel.WARN_NONE

var _camera: Node3D
var _player: Player
var _o2_label: Label3D
var _map: HelmetMap


## Swatch for the readout at a warning [param level].
func swatch_for(level: int) -> StringName:
	match level:
		DiveSuitModel.WARN_LOW:
			return low_swatch
		DiveSuitModel.WARN_CRITICAL:
			return critical_swatch
	return text_swatch


func _ready() -> void:
	_camera = get_node_or_null(camera_path) as Node3D
	_player = get_node_or_null(player_path) as Player
	_o2_label = get_node_or_null("O2") as Label3D
	_map = get_node_or_null("Map") as HelmetMap
	_apply(null)


func _process(_delta: float) -> void:
	var suit: DiveSuit = _player.worn_suit() if _player != null else null
	if suit == null or not _camera_is_active():
		_apply(null)
		return
	_apply(suit.model)


func _camera_is_active() -> bool:
	var cam: Camera3D = _camera as Camera3D
	return cam == null or cam.current


## Shows the readout for [param model], or hides the display when null.
func _apply(model: DiveSuitModel) -> void:
	o2 = model.air_fraction() if model != null else 0.0
	warning = model.warning_level() if model != null else DiveSuitModel.WARN_NONE
	visible = model != null
	if _o2_label == null:
		return
	_o2_label.text = "O2 %d%%" % roundi(o2 * 100.0)
	_o2_label.modulate = Palette.main().color(swatch_for(warning))
