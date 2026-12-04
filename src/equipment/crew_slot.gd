class_name CrewSlot
extends Node
## Marks a worn suit as one crew slot (1 to 4): the upper-arm band surface takes the `crew_band_<n>` role material and
## every `Number*` anchor of the suit carries the slot number as a Label3D, so no decal or texture is needed.
## Put it under the suit scene root (hard_suit.tscn), or set [member suit].

const SLOTS: int = 4
const BAND_PREFIX: String = "crew_band_"
const ANCHOR_PREFIX: String = "Number"
const LABEL_NAME: String = "SlotNumber"
## Paint swatch of the number text.
const TEXT_SWATCH: StringName = &"fish_white"
## Height of the number glyphs (m) and how far the text stands off its plate.
const TEXT_SIZE_M: float = 0.12
const TEXT_OFFSET_M: float = 0.004

## The suit to dress; the parent when unset.
@export var suit: Node3D
## 1 to 4. Out-of-range values are clamped.
@export_range(1, 4) var slot: int = 1:
	set(v):
		slot = clampi(v, 1, SLOTS)
		if is_node_ready():
			_apply()


func _ready() -> void:
	if suit == null:
		suit = get_parent() as Node3D
	_apply()


## Select slot `n` (1 to 4).
func set_slot(n: int) -> void:
	slot = n


## The role name of the band for the current slot.
func band_role() -> String:
	return BAND_PREFIX + str(slot)


## The number Label3D on each anchor.
func number_labels() -> Array[Label3D]:
	var out: Array[Label3D] = []
	if suit == null:
		return out
	for c: Node in suit.get_children():
		if c is Marker3D and String(c.name).begins_with(ANCHOR_PREFIX):
			var l: Label3D = c.get_node_or_null(LABEL_NAME) as Label3D
			if l != null:
				out.append(l)
	return out


## The mesh instances that have a band surface, with the surface index of each.
func band_surfaces() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if suit == null:
		return out
	for n: Node in suit.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh == null:
			continue
		for i: int in mi.mesh.get_surface_count():
			var m: Material = mi.mesh.surface_get_material(i)
			if m != null and m.resource_name.begins_with(BAND_PREFIX):
				out.append({"mesh": mi, "surface": i})
	return out


func _apply() -> void:
	if suit == null:
		return
	var role: Material = RoleMaterial.lookup(band_role())
	for s: Dictionary in band_surfaces():
		(s["mesh"] as MeshInstance3D).set_surface_override_material(int(s["surface"]), role)
	for c: Node in suit.get_children():
		if c is Marker3D and String(c.name).begins_with(ANCHOR_PREFIX):
			_label_for(c as Marker3D).text = str(slot)


func _label_for(anchor: Marker3D) -> Label3D:
	var l: Label3D = anchor.get_node_or_null(LABEL_NAME) as Label3D
	if l == null:
		l = Label3D.new()
		l.name = LABEL_NAME
		l.pixel_size = TEXT_SIZE_M / 64.0
		l.font_size = 64
		l.outline_size = 0
		l.double_sided = false
		l.modulate = Palette.main().color(TEXT_SWATCH)
		l.position = Vector3(0.0, 0.0, TEXT_OFFSET_M)
		anchor.add_child(l)
	return l
