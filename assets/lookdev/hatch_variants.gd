@tool
extends Node3D
## Look-dev bench for the wear experiment: every decimation variant of the capsule wall hatch (frame and leaf, closed) in
## a row, each drawn with [member look] plus its own baked maps (tools/lookdev/bake_wear_maps.py). Edit [member look]
## in the Inspector and every variant follows. A variant whose GLB is missing (the large ones are not committed; see
## tools/lookdev/make_hatch_lookdev.*) shows only its label.

const PARTS: Array[String] = ["frame", "leaf"]
## The leaf's hinge axis from the opening's centre, and how far its front plane sits behind the wall face (m).
const HINGE_X: float = 0.32
const LEAF_GAP: float = 0.012

@export var look: ShaderMaterial:
	set(v):
		if look != null and look.changed.is_connected(_rebuild_soon):
			look.changed.disconnect(_rebuild_soon)
		look = v
		if look != null:
			look.changed.connect(_rebuild_soon)
		_rebuild_soon()
@export_dir var folder: String = "res://assets/lookdev/capsule_wall_hatch"
@export var prefix: String = "capsule_wall_hatch_left"
@export var spacing_m: float = 1.1
@export var rebuild: bool = false:
	set(v):
		_rebuild_soon()

var _pending: bool = false


func _ready() -> void:
	_build()


func _rebuild_soon() -> void:
	if _pending or not is_inside_tree():
		return
	_pending = true
	_build.call_deferred()


func _variants() -> Array:
	var f: FileAccess = FileAccess.open(folder.path_join(prefix + "_frame_variants.json"), FileAccess.READ)
	if f == null:
		return []
	var doc: Variant = JSON.parse_string(f.get_as_text())
	return (doc as Dictionary).get("variants", []) if doc is Dictionary else []


func _build() -> void:
	_pending = false
	for c: Node in get_children():
		if c.has_meta(&"lookdev"):
			remove_child(c)
			c.queue_free()
	var i: int = 0
	for v: Variant in _variants():
		var row: Dictionary = v as Dictionary
		var tag: String = String(row["tag"]) if row.has("tag") else ("k%s" % str(row["keep"])).replace(".", "p")
		var title: String = ("keep %d%%" % roundi(float(row["keep"]) * 100.0)) if row.get("keep") != null else tag
		var slot: Node3D = Node3D.new()
		slot.name = tag
		slot.set_meta(&"lookdev", true)
		slot.position = Vector3(i * spacing_m, 0.0, 0.0)
		add_child(slot)
		var tris: int = 0
		var missing: bool = false
		for part: String in PARTS:
			var base: String = folder.path_join("%s_%s_%s" % [prefix, part, tag])
			if not ResourceLoader.exists(base + ".glb"):
				missing = true
				continue
			var inst: Node3D = (load(base + ".glb") as PackedScene).instantiate() as Node3D
			if part == "leaf":
				inst.position = Vector3(-HINGE_X, 0.0, -LEAF_GAP)
			slot.add_child(inst)
			for mi: Node in inst.find_children("*", "MeshInstance3D", true, false):
				(mi as MeshInstance3D).material_override = _material(base)
				tris += (mi as MeshInstance3D).mesh.get_faces().size() / 3
		var label: Label3D = Label3D.new()
		label.text = "%s\n%s" % [title, ("%d triangles" % tris) if not missing else "not generated"]
		label.position = Vector3(0.0, -0.8, 0.1)
		label.pixel_size = 0.002
		slot.add_child(label)
		i += 1


func _material(base: String) -> Material:
	if look == null:
		return null
	var m: ShaderMaterial = look.duplicate() as ShaderMaterial
	for p: Array in [["baked_normal", "_normal.png"], ["ao_map", "_ao.png"], ["edge_map", "_edges.png"]]:
		if ResourceLoader.exists(base + String(p[1])):
			m.set_shader_parameter(String(p[0]), load(base + String(p[1])))
	return m
