@tool
class_name MaterialInstance
extends ShaderMaterial
## A material that inherits from another (docs/palette.md). Its shader is [member parent]'s shader, and its
## shader parameters are the parent's with [member overrides] on top. Parents nest (master, look, asset), and a
## change anywhere up the chain refreshes every instance below it, in the editor and in the game. Setting a
## shader parameter on an instance (the Inspector does) records an override; setting it back to the inherited
## value, the revert arrow, or [method clear_override] returns it to inheriting.
##
## The instance pushes shader and parameters straight to the renderer and leaves its own [member shader] and
## parameter store empty, so it saves as the parent and the overrides only. Read values with [method get_parameter]
## and the shader with [method get_parent_shader]; [method get_shader_parameter] sees nothing here. A parent that is
## a plain ShaderMaterial must emit [signal changed] after a parameter changes from code (the Inspector does so
## itself; Godot does not for set_shader_parameter).

const PREFIX: String = "shader_parameter/"

## The material this one inherits from: a look, or another MaterialInstance. A parent that would make a loop is
## refused with an error.
@export var parent: ShaderMaterial = null:
	set(v):
		if v == parent:
			return
		if _makes_cycle(v):
			push_error("MaterialInstance: parent chain would loop; parent not set")
			return
		if parent != null and parent.changed.is_connected(refresh):
			parent.changed.disconnect(refresh)
		parent = v
		if parent != null:
			parent.changed.connect(refresh)
		refresh()
## Shader parameter name to value, only what differs from the parent. Parameters not named here are inherited.
@export var overrides: Dictionary = {}:
	set(v):
		overrides = v
		refresh()

var _uniforms: Array[Dictionary] = []
var _pushed: Array[StringName] = []


## Whether giving this material [param candidate] as its parent would loop the chain.
func _makes_cycle(candidate: ShaderMaterial) -> bool:
	var node: ShaderMaterial = candidate
	var steps: int = 0
	while node != null:
		if node == self:
			return true
		var mi: MaterialInstance = node as MaterialInstance
		node = mi.parent if mi != null else null
		steps += 1
		if steps > 1000:
			return true
	return false


## The shader this instance draws with: the nearest real material up the chain.
func get_parent_shader() -> Shader:
	if parent == null:
		return null
	var mi: MaterialInstance = parent as MaterialInstance
	return mi.get_parent_shader() if mi != null else parent.shader


## The value of [param name] with no override here: the parent's, or null for the shader's default.
func get_inherited(name: StringName) -> Variant:
	if parent == null:
		return null
	var mi: MaterialInstance = parent as MaterialInstance
	return mi.get_parameter(name) if mi != null else parent.get_shader_parameter(name)


## The value of [param name] after inheritance and overrides, or null for the shader's default.
func get_parameter(name: StringName) -> Variant:
	if overrides.has(name):
		return overrides[name]
	return get_inherited(name)


func is_overridden(name: StringName) -> bool:
	return overrides.has(name)


## Return one parameter to the value it inherits.
func clear_override(name: StringName) -> void:
	if overrides.erase(name):
		refresh()


## Push shader and parameters to the renderer from the parent and the overrides.
func refresh() -> void:
	var shader_in: Shader = get_parent_shader()
	var rid: RID = get_rid()
	RenderingServer.material_set_shader(rid, shader_in.get_rid() if shader_in != null else RID())
	_uniforms.clear()
	if shader_in != null:
		for u: Dictionary in shader_in.get_shader_uniform_list():
			_uniforms.append(u)
	for n: StringName in _pushed:
		RenderingServer.material_set_param(rid, n, null)
	_pushed.clear()
	for u: Dictionary in _uniforms:
		_push(rid, StringName(u["name"]))
	for k: Variant in overrides:
		if not _pushed.has(StringName(k)):
			_push(rid, StringName(k))
	notify_property_list_changed()
	emit_changed()


func _push(rid: RID, name: StringName) -> void:
	var value: Variant = get_parameter(name)
	if value is Resource and value.has_method("get_rid"):
		value = (value as Resource).get_rid()
	RenderingServer.material_set_param(rid, name, value)
	_pushed.append(name)


func _get_property_list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for u: Dictionary in _uniforms:
		var n: StringName = StringName(u["name"])
		var usage: int = PROPERTY_USAGE_EDITOR
		if overrides.has(n):
			usage |= PROPERTY_USAGE_STORAGE
		out.append({
			"name": PREFIX + String(n),
			"type": u["type"],
			"hint": u.get("hint", PROPERTY_HINT_NONE),
			"hint_string": u.get("hint_string", ""),
			"usage": usage,
		})
	return out


func _get(property: StringName) -> Variant:
	if not String(property).begins_with(PREFIX):
		return null
	var n: StringName = StringName(String(property).trim_prefix(PREFIX))
	var value: Variant = get_parameter(n)
	if value == null and parent != null and get_parent_shader() != null:
		value = RenderingServer.shader_get_parameter_default(get_parent_shader().get_rid(), n)
	return value


## An edit of a shader parameter on this instance is an override (or, back at the inherited value, none).
func _set(property: StringName, value: Variant) -> bool:
	if not String(property).begins_with(PREFIX):
		return false
	var key: StringName = StringName(String(property).trim_prefix(PREFIX))
	var inherited: Variant = get_inherited(key)
	if typeof(value) == typeof(inherited) and value == inherited:
		overrides.erase(key)
	else:
		overrides[key] = value
	refresh()
	return true


func _property_can_revert(property: StringName) -> bool:
	return String(property).begins_with(PREFIX) and overrides.has(StringName(String(property).trim_prefix(PREFIX)))


func _property_get_revert(property: StringName) -> Variant:
	return get_inherited(StringName(String(property).trim_prefix(PREFIX)))
