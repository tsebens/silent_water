class_name NetworkContactsLayer
extends Node3D
## The network picture's contacts on a [HoloMap]: one square marker per contact (the sonar marks are round).
## Live contacts are solid squares. On disconnect every marker becomes an outline square and its brightness
## follows the model's age intensity (never below the floor). Markers are keyed by contact id and are never
## removed by a disconnection. Reads only [NetworkPicture], so both holograms build the same markers.

## Marker edge (display metres).
const EDGE: float = 0.014
## Outline bar thickness as a fraction of the edge.
const BAR: float = 0.18
const SWATCH: StringName = &"light_infra_yellow"
## Display-metre lift above the relief.
const LIFT: float = 0.006

## Makes the glowing material for a colour: (Color) -> Material. Set by the holo; a plain unshaded one otherwise.
var material_factory: Callable = Callable()

var _picture: NetworkPicture = null
var _markers: Dictionary = {}  # contact id -> MeshInstance3D
var _solid: Mesh = null
var _outline: Mesh = null
var _readout: String = ""


static func marker_color() -> Color:
	return Palette.main().color(SWATCH)


## Follow [param picture] from now on and rebuild from it.
func bind(picture: NetworkPicture) -> void:
	if _picture != null and _picture.changed.is_connected(refresh):
		_picture.changed.disconnect(refresh)
	_picture = picture
	if _picture != null:
		_picture.changed.connect(refresh)
	refresh()


func picture() -> NetworkPicture:
	return _picture


## The picture's readout string (`NETWORK · LIVE`, `NETWORK · <n> MIN AGO`), or "" when unbound.
func readout() -> String:
	return "" if _picture == null else _picture.readout()


## Syncs the markers with the picture: adds new contacts, restyles all (solid live, outline frozen).
## Also called as time passes, since the frozen brightness changes with age.
func refresh() -> void:
	if _picture == null:
		return
	var seen: Dictionary = {}
	for c: Dictionary in _picture.visible_contacts():
		var id: int = int(c["id"])
		seen[id] = true
		var mi: MeshInstance3D = _markers.get(id) as MeshInstance3D
		if mi == null:
			mi = MeshInstance3D.new()
			mi.name = "Contact%d" % id
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			_markers[id] = mi
		mi.set_meta(&"world", c["pos"] as Vector3)
		mi.set_meta(&"contact_id", id)
		_style(mi, bool(c["live"]), float(c["intensity"]))
	# Contacts the model dropped (trimmed, or another subnetwork's) go; a disconnection never drops any.
	for id: int in _markers.keys():
		if not seen.has(id):
			(_markers[id] as Node).queue_free()
			_markers.erase(id)


func clear() -> void:
	for mi: Node in _markers.values():
		mi.queue_free()
	_markers.clear()


## Positions the markers, given a world-to-display mapping.
func update_positions(to_display: Callable) -> void:
	for n: Node in get_children():
		var n3: Node3D = n as Node3D
		if n3.has_meta(&"world"):
			n3.position = (to_display.call(n3.get_meta(&"world") as Vector3) as Vector3) + Vector3(0, LIFT, 0)


func markers() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for mi: Variant in _markers.values():
		if not (mi as Node).is_queued_for_deletion():
			out.append(mi as MeshInstance3D)
	return out


## True when the marker is the solid (live) form, false for the outline.
static func is_solid(mi: MeshInstance3D) -> bool:
	return bool(mi.get_meta(&"solid", false))


## Brightness the marker is drawn at (1 live).
static func brightness(mi: MeshInstance3D) -> float:
	return float(mi.get_meta(&"intensity", 0.0))


func _style(mi: MeshInstance3D, live: bool, intensity: float) -> void:
	if mi.material_override == null:
		mi.material_override = _material(marker_color())
	mi.mesh = _solid_mesh() if live else _outline_mesh()
	mi.set_meta(&"solid", live)
	mi.set_meta(&"intensity", intensity)
	var m: Material = mi.material_override
	if m is ShaderMaterial:
		var sm: ShaderMaterial = m as ShaderMaterial
		if not mi.has_meta(&"base_alpha"):
			mi.set_meta(&"base_alpha", float(sm.get_shader_parameter(&"alpha")))
		sm.set_shader_parameter(&"alpha", float(mi.get_meta(&"base_alpha")) * intensity)
	elif m is StandardMaterial3D:
		var c: Color = marker_color()
		c.a = intensity
		(m as StandardMaterial3D).albedo_color = c


func _material(c: Color) -> Material:
	if material_factory.is_valid():
		return material_factory.call(c) as Material
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = c
	return m


func _solid_mesh() -> Mesh:
	if _solid == null:
		var b: BoxMesh = BoxMesh.new()
		b.size = Vector3(EDGE, EDGE * BAR, EDGE)
		_solid = b
	return _solid


## A square frame lying flat: four bars.
func _outline_mesh() -> Mesh:
	if _outline == null:
		var t: float = EDGE * BAR
		var st: SurfaceTool = SurfaceTool.new()
		for bar: Array in [[EDGE, t, Vector3(0, 0, (EDGE - t) * 0.5)], [EDGE, t, Vector3(0, 0, -(EDGE - t) * 0.5)]]:
			var b: BoxMesh = BoxMesh.new()
			b.size = Vector3(bar[0], t, t)
			st.append_from(b, 0, Transform3D(Basis(), bar[2]))
		for sx: float in [-1.0, 1.0]:
			var b2: BoxMesh = BoxMesh.new()
			b2.size = Vector3(t, t, EDGE - 2.0 * t)
			st.append_from(b2, 0, Transform3D(Basis(), Vector3(sx * (EDGE - t) * 0.5, 0, 0)))
		_outline = st.commit()
	return _outline
