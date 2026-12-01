@tool
class_name TerrainLabShortcuts
extends RefCounted
## The Terrain Lab's keyboard shortcuts: a registry of actions with defaults chosen not to collide with each other
## or with the editor's own (which lean on Ctrl and the F keys; these use Alt). Bindings can be rebound and are
## stored per machine as a plain dictionary (action id to keycode and modifier flags).

const RUN: StringName = &"run"
const RANDOMIZE_RUN: StringName = &"randomize_run"
const SNAP_CAMERA: StringName = &"snap_camera"
const OPEN_PREVIEW: StringName = &"open_preview"

## Keys the viewports handle themselves while focused (not rebindable, no Alt, so not in [constant DEFAULTS]):
## the camera controls. Tab is consumed there, so it does not move editor focus.
const VIEW_KEYS: Array[Dictionary] = [
	{"keys": "Tab", "label": "Swap the orbit and fly cameras (keeps the view)"},
	{"keys": "Middle-drag", "label": "Orbit (orbit camera)"},
	{"keys": "Shift+middle-drag", "label": "Pan (orbit camera)"},
	{"keys": "Wheel", "label": "Zoom toward the pivot (orbit camera)"},
	{"keys": "F or double-click", "label": "Pivot on the terrain under the cursor (orbit camera)"},
	{"keys": "WASD, Q/E, Shift, right mouse", "label": "Fly camera"},
]

## Action id, label and default binding (keycode and modifiers), in display order.
const DEFAULTS: Array[Dictionary] = [
	{"id": &"run", "label": "Run the pipeline", "keycode": KEY_R, "alt": true, "shift": false},
	{"id": &"randomize_run", "label": "Randomize the seed and run", "keycode": KEY_R, "alt": true, "shift": true},
	{"id": &"snap_camera", "label": "Snap the camera to the default view", "keycode": KEY_HOME, "alt": true, "shift": false},
	{"id": &"open_preview", "label": "Open the preview scene", "keycode": KEY_P, "alt": true, "shift": false},
]

## Action id to {"keycode": int, "alt": bool, "shift": bool}.
var _bindings: Dictionary = {}


func _init() -> void:
	reset()


func reset() -> void:
	_bindings.clear()
	for d: Dictionary in DEFAULTS:
		_bindings[d["id"]] = {"keycode": d["keycode"], "alt": d["alt"], "shift": d["shift"]}


func actions() -> Array[StringName]:
	var out: Array[StringName] = []
	for d: Dictionary in DEFAULTS:
		out.append(d["id"] as StringName)
	return out


func binding(id: StringName) -> Dictionary:
	return (_bindings.get(id, {}) as Dictionary).duplicate()


## Human-readable binding, e.g. "Alt+Shift+R".
func describe(id: StringName) -> String:
	if not _bindings.has(id):
		return ""
	var b: Dictionary = _bindings[id]
	var s: String = ""
	if b["alt"]:
		s += "Alt+"
	if b["shift"]:
		s += "Shift+"
	return s + OS.get_keycode_string(b["keycode"] as int)


## The action bound to this key event, or &"" for none.
func action_for(event: InputEvent) -> StringName:
	var k: InputEventKey = event as InputEventKey
	if k == null or not k.pressed or k.echo or k.ctrl_pressed or k.meta_pressed:
		return &""
	var code: int = k.keycode as int
	for id: StringName in _bindings:
		var b: Dictionary = _bindings[id]
		if b["keycode"] == code and b["alt"] == k.alt_pressed and b["shift"] == k.shift_pressed:
			return id
	return &""


## Rebinds an action. Refuses (ERR_ALREADY_EXISTS) a binding another action holds, and (ERR_DOES_NOT_EXIST) an
## unknown action.
func rebind(id: StringName, keycode: int, alt: bool, shift: bool) -> Error:
	if not _bindings.has(id):
		return ERR_DOES_NOT_EXIST
	for other: StringName in _bindings:
		var b: Dictionary = _bindings[other]
		if other != id and b["keycode"] == keycode and b["alt"] == alt and b["shift"] == shift:
			return ERR_ALREADY_EXISTS
	_bindings[id] = {"keycode": keycode, "alt": alt, "shift": shift}
	return OK


## Pairs of actions sharing one binding (empty when the registry is sound).
func collisions() -> Array[Array]:
	var out: Array[Array] = []
	var ids: Array = _bindings.keys()
	for i: int in ids.size():
		for j: int in range(i + 1, ids.size()):
			if _bindings[ids[i]] == _bindings[ids[j]]:
				out.append([ids[i], ids[j]])
	return out


func to_dict() -> Dictionary:
	var out: Dictionary = {}
	for id: StringName in _bindings:
		out[String(id)] = (_bindings[id] as Dictionary).duplicate()
	return out


## Restores saved bindings; unknown actions and malformed or colliding entries are ignored.
func from_dict(d: Dictionary) -> void:
	for key: Variant in d:
		var id: StringName = StringName(str(key))
		var b: Variant = d[key]
		if _bindings.has(id) and b is Dictionary and (b as Dictionary).has_all(["keycode", "alt", "shift"]):
			rebind(id, (b as Dictionary)["keycode"] as int, (b as Dictionary)["alt"] as bool, (b as Dictionary)["shift"] as bool)
