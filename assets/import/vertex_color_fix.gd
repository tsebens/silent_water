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
##   is created only when absent and never overwritten, so tweaks made in the Inspector last.
## - Any other surface shows its vertex colours: Godot imports glTF vertex colours but does not apply them to the
##   albedo by default (assets from the image-to-3D route and the Onshape import).

const LOOKS_DIR: String = "res://assets/materials/looks/"
## Roles that wear, by the look they take, when no look file is named after the role itself. Tristan owns the looks.
const ROLE_LOOKS: Dictionary = {
	&"hull_metal": &"painted_steel",
	&"interior_panel": &"painted_steel",
	&"control_interface": &"orange_paint",
	&"interior_dark": &"dark_paint",
	&"trim_black": &"dark_paint",
}
## Shader parameter each baked map fills, by the map's file suffix.
const MAPS: Dictionary = {
	"normal": &"baked_normal",
	"ao": &"ao_map",
	"edges": &"edge_map",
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


## The look a role wears, or null.
static func look_for(role: String) -> ShaderMaterial:
	if role.is_empty() or not role.is_valid_filename():
		return null
	var path: String = LOOKS_DIR + role + ".tres"
	if not ResourceLoader.exists(path) and ROLE_LOOKS.has(StringName(role)):
		path = LOOKS_DIR + String(ROLE_LOOKS[StringName(role)]) + ".tres"
	if not ResourceLoader.exists(path):
		return null
	return load(path) as ShaderMaterial


## The asset's MaterialInstance for [param role] on the part [param glb_path], made if absent; null when the role has
## no look or the part lacks any of its three maps.
static func _wear_instance(glb_path: String, role: String) -> Material:
	if glb_path.is_empty():
		return null
	var look: ShaderMaterial = look_for(role)
	if look == null:
		return null
	var dir: String = glb_path.get_base_dir()
	var part: String = glb_path.get_file().get_basename()
	var maps: Dictionary = {}
	for kind: String in MAPS:
		var map_path: String = "%s/%s_%s.png" % [dir, part, kind]
		if not FileAccess.file_exists(map_path):
			return null
		maps[kind] = map_path
	var out_path: String = "%s/materials/%s_%s.tres" % [dir, part, role]
	if not FileAccess.file_exists(out_path):
		var overrides: Dictionary = {}
		for kind: String in MAPS:
			var tex: Texture2D = (map_loader.call(maps[kind]) if map_loader.is_valid() else load(maps[kind])) as Texture2D
			if tex == null:
				push_warning("VertexColorFix: cannot load baked map " + String(maps[kind]))
				return null
			overrides[MAPS[kind]] = tex
		var inst: MaterialInstance = MaterialInstance.new()
		inst.parent = look
		inst.overrides = overrides
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		if ResourceSaver.save(inst, out_path) != OK:
			push_warning("VertexColorFix: cannot save " + out_path)
			return null
	return load(out_path) as Material
