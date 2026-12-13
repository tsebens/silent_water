class_name VertexColorFix
extends RefCounted
## Gives every surface under a node its proper material, on import. Used by the shared post-import script; kept
## separate so unit tests can call it.
##
## - A surface whose material is named after a palette role (docs/palette.md) gets that role's shared material, so
##   a palette change reaches it with no re-import. Generated assets (cadkit) name roles.
## - A surface whose material is an external resource (a non-empty resource_path: a designer chose it in the Import
##   dock, Advanced Import Settings > Materials > Use External) is left exactly as it is: no role lookup, no
##   vertex colours. Overrides are keyed by surface name in the GLB's .import; `cadkit verify` warns on stale ones.
## - A role-named surface whose role has a look (LOOKS_DIR), on a part with baked maps beside its GLB
##   (<part>_normal.png, <part>_ao.png, <part>_edges.png; the part is the GLB's name), gets
##   <asset>/materials/<part>_<role>.tres: a MaterialInstance of the look with the three maps as overrides. The file
##   is created only when absent and never overwritten, so tweaks made in the Inspector last. A look on the edge-wear
##   paint shader (the coats: coat_grey, ...) reads one packed map instead, <part>_wear.png (R occlusion, G edges).
##   The hull role (hull_metal) takes the grey coat on any part that has the packed map, the cadkit steel otherwise.
##   A part may name the look a role takes on it in <part>_looks.json beside its GLB ({"hull_metal": "coat_grey"},
##   written by its build script); that wins over the role's own look.
## - Any other surface shows its vertex colours: Godot imports glTF vertex colours but does not apply them to the
##   albedo by default (assets from the image-to-3D route and the Onshape import).

const LOOKS_DIR: String = "res://assets/palette/looks/"
## Roles that wear, by the looks they take, when no look file is named after the role itself: the first look whose
## baked maps the part has. The hull takes the sub's grey coat (Tristan 2026-12-13, #2405), which reads the packed wear
## map; a part baked without one keeps the cadkit steel. Tristan owns the looks.
const ROLE_LOOKS: Dictionary = {
	&"hull_metal": [&"coat_grey", &"painted_steel"],
	&"interior_panel": [&"painted_steel"],
	&"control_interface": [&"orange_paint"],
	&"interior_dark": [&"dark_paint"],
	&"trim_black": [&"dark_paint"],
}
## Shader parameter each baked map fills, by the map's file suffix.
const MAPS: Dictionary = {
	"normal": &"baked_normal",
	"ao": &"ao_map",
	"edges": &"edge_map",
}

## The one map a look on the edge-wear paint shader reads (its `wear_map` uniform), by file suffix.
const PACKED_MAPS: Dictionary = {
	"wear": &"wear_map",
}

## Loads a baked map by path; null if it is not imported yet (then the instance is made on the next import). A seam
## for tests, whose fixture images are never imported.
static var map_loader: Callable = Callable()


## [param glb_path] is the imported GLB (res://.../<part>.glb); empty skips baked-map instances.
static func apply(node: Node, glb_path: String = "") -> void:
	var mi: MeshInstance3D = node as MeshInstance3D
	if mi != null and mi.mesh != null:
		var mesh: Mesh = mi.mesh
		for s: int in mesh.get_surface_count():
			var current: Material = mesh.surface_get_material(s)
			if current != null and not current.resource_path.is_empty():
				continue
			var wear: Material = _wear_instance(glb_path, current.resource_name if current != null else "")
			if wear != null:
				mesh.surface_set_material(s, wear)
				continue
			var role: Material = RoleMaterial.lookup_any(current.resource_name if current != null else "")
			if role != null:
				mesh.surface_set_material(s, role)
				continue
			var mat: BaseMaterial3D = current as BaseMaterial3D
			if mat == null:
				mat = StandardMaterial3D.new()
				mesh.surface_set_material(s, mat)
			mat.vertex_color_use_as_albedo = true
	for child: Node in node.get_children():
		apply(child, glb_path)


## The look a part names for [param role] in <part>_looks.json beside [param glb_path], or "".
static func part_look(glb_path: String, role: String) -> String:
	if glb_path.is_empty():
		return ""
	var path: String = "%s/%s_looks.json" % [glb_path.get_base_dir(), glb_path.get_file().get_basename()]
	if not FileAccess.file_exists(path):
		return ""
	var named: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary
	var look: String = String(named.get(role, "")) if named != null else ""
	return look if look.is_valid_filename() else ""


## The baked maps a look reads, file suffix to shader parameter: the packed wear map for a look on the edge-wear paint
## shader, the three separate maps otherwise.
static func maps_for(look: ShaderMaterial) -> Dictionary:
	var inst: MaterialInstance = look as MaterialInstance
	var shader: Shader = inst.get_parent_shader() if inst != null else look.shader
	if shader != null:
		for u: Dictionary in shader.get_shader_uniform_list():
			if u["name"] == "wear_map":
				return PACKED_MAPS
	return MAPS


## The looks a role may wear, best first; empty when it has none. On the part at [param glb_path], the look that part
## names for the role is the only one; otherwise a look file named after the role, then the role's looks in ROLE_LOOKS.
static func looks_for(role: String, glb_path: String = "") -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	if role.is_empty() or not role.is_valid_filename():
		return out
	var names: Array[String] = []
	var named: String = part_look(glb_path, role)
	if not named.is_empty():
		names.append(named)
	else:
		names.append(role)
		for look: StringName in ROLE_LOOKS.get(StringName(role), []):
			names.append(String(look))
	for n: String in names:
		var path: String = LOOKS_DIR + n + ".tres"
		if ResourceLoader.exists(path):
			var look: ShaderMaterial = load(path) as ShaderMaterial
			if look != null:
				out.append(look)
	return out


## The look a role wears first (see [method looks_for]), or null.
static func look_for(role: String, glb_path: String = "") -> ShaderMaterial:
	var looks: Array[ShaderMaterial] = looks_for(role, glb_path)
	return looks[0] if not looks.is_empty() else null


## The paths of the baked maps [param look] reads on the part at [param glb_path], by file suffix; empty if any is missing.
static func _part_maps(glb_path: String, look: ShaderMaterial) -> Dictionary:
	var maps: Dictionary = {}
	for kind: String in maps_for(look):
		var map_path: String = "%s/%s_%s.png" % [glb_path.get_base_dir(), glb_path.get_file().get_basename(), kind]
		if not FileAccess.file_exists(map_path):
			return {}
		maps[kind] = map_path
	return maps


## The asset's MaterialInstance for [param role] on the part [param glb_path], made if absent; null when the role has
## no look or the part lacks the maps every one of its looks reads.
static func _wear_instance(glb_path: String, role: String) -> Material:
	if glb_path.is_empty():
		return null
	var look: ShaderMaterial = null
	var maps: Dictionary = {}
	for candidate: ShaderMaterial in looks_for(role, glb_path):
		maps = _part_maps(glb_path, candidate)
		if not maps.is_empty():
			look = candidate
			break
	if look == null:
		return null
	var kinds: Dictionary = maps_for(look)
	var dir: String = glb_path.get_base_dir()
	var part: String = glb_path.get_file().get_basename()
	var out_path: String = "%s/materials/%s_%s.tres" % [dir, part, role]
	if not FileAccess.file_exists(out_path):
		var overrides: Dictionary = {}
		for kind: String in kinds:
			var tex: Texture2D = (map_loader.call(maps[kind]) if map_loader.is_valid() else load(maps[kind])) as Texture2D
			if tex == null:
				push_warning("VertexColorFix: cannot load baked map " + String(maps[kind]))
				return null
			overrides[kinds[kind]] = tex
		var inst: MaterialInstance = MaterialInstance.new()
		inst.parent = look
		inst.overrides = overrides
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		if ResourceSaver.save(inst, out_path) != OK:
			push_warning("VertexColorFix: cannot save " + out_path)
			return null
	return load(out_path) as Material
