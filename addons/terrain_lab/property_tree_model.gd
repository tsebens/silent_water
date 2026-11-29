@tool
class_name TerrainLabPropertyTree
extends RefCounted
## Builds the nested, collapsible parameter groups from a Resource's exported properties, so a new export
## shows up in its group without UI work. Nodes are Dictionaries:
##   group:    {"kind": "group", "label", "key", "children": Array[Dictionary]}
##   property: {"kind": "int"|"float"|"bool"|"enum"|"curve"|"vector"|"text"|"array"|"other",
##              "label", "key", "owner": Resource, "name": String, plus "min"/"max"/"step", "options"}
## `key` is a slash path, stable between runs, used to remember collapse state.

const GROUP_KIND: String = "group"


## The group for one Resource: its exports, with @export_group / @export_subgroup as nested groups and
## nested Resources (except curves) as groups of their own.
static func build(res: Resource, label: String, parent_key: String = "") -> Dictionary:
	var key: String = _join(parent_key, label)
	var node: Dictionary = {"kind": GROUP_KIND, "label": label, "key": key, "children": [] as Array[Dictionary]}
	var children: Array[Dictionary] = node["children"] as Array[Dictionary]
	var group: Dictionary = {}
	var sub: Dictionary = {}
	for p: Dictionary in res.get_property_list():
		var usage: int = p["usage"] as int
		if usage & PROPERTY_USAGE_CATEGORY:
			group = {}
			sub = {}
			continue
		if usage & PROPERTY_USAGE_GROUP:
			group = {}
			sub = {}
			if (p["name"] as String) != "":
				group = _ensure_group(children, p["name"] as String, key)
			continue
		if usage & PROPERTY_USAGE_SUBGROUP:
			sub = {}
			if (p["name"] as String) != "" and not group.is_empty():
				sub = _ensure_group(group["children"] as Array[Dictionary], p["name"] as String, group["key"] as String)
			continue
		if not (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) or not (usage & PROPERTY_USAGE_EDITOR):
			continue
		var target: Array[Dictionary] = children
		var target_key: String = key
		if not sub.is_empty():
			target = sub["children"] as Array[Dictionary]
			target_key = sub["key"] as String
		elif not group.is_empty():
			target = group["children"] as Array[Dictionary]
			target_key = group["key"] as String
		var item: Dictionary = _item(res, p, target_key)
		if not item.is_empty():
			target.append(item)
	_prune(node)
	return node


static func _ensure_group(into: Array[Dictionary], label: String, parent_key: String) -> Dictionary:
	var g: Dictionary = {"kind": GROUP_KIND, "label": label, "key": _join(parent_key, label), "children": [] as Array[Dictionary]}
	into.append(g)
	return g


static func _item(res: Resource, p: Dictionary, parent_key: String) -> Dictionary:
	var pname: String = p["name"] as String
	var type: int = p["type"] as int
	var hint: int = p["hint"] as int
	var hint_string: String = p["hint_string"] as String
	var label: String = pname.capitalize()
	var key: String = _join(parent_key, pname)
	var item: Dictionary = {"kind": "other", "label": label, "key": key, "owner": res, "name": pname}
	match type:
		TYPE_BOOL:
			item["kind"] = "bool"
		TYPE_INT, TYPE_STRING, TYPE_STRING_NAME:
			if hint == PROPERTY_HINT_ENUM:
				item["kind"] = "enum"
				item["options"] = _enum_options(hint_string)
			elif type == TYPE_INT:
				item["kind"] = "int"
				_range(item, hint, hint_string, 1.0)
			else:
				item["kind"] = "text"
		TYPE_FLOAT:
			item["kind"] = "float"
			_range(item, hint, hint_string, 0.001)
		TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I:
			item["kind"] = "vector"
		TYPE_ARRAY:
			item["kind"] = "array"
		TYPE_OBJECT:
			var v: Variant = res.get(pname)
			if v is Curve:
				item["kind"] = "curve"
			elif v is Resource and (v as Resource).get_script() != null:
				var g: Dictionary = build(v as Resource, label, parent_key)
				g["property"] = pname
				return g
			elif v == null:
				item["kind"] = "other"
		_:
			item["kind"] = "other"
	return item


## Options of an enum hint "A,B:5,C" as [{"label", "value"}], values counted as Godot counts them.
static func _enum_options(hint_string: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var next: int = 0
	for part: String in hint_string.split(","):
		var bits: PackedStringArray = part.split(":")
		if bits.size() > 1 and bits[1].is_valid_int():
			next = bits[1].to_int()
		out.append({"label": bits[0].strip_edges(), "value": next})
		next += 1
	return out


static func _range(item: Dictionary, hint: int, hint_string: String, default_step: float) -> void:
	item["min"] = -1.0e9
	item["max"] = 1.0e9
	item["step"] = default_step
	if hint == PROPERTY_HINT_RANGE:
		var bits: PackedStringArray = hint_string.split(",")
		if bits.size() >= 2:
			item["min"] = bits[0].to_float()
			item["max"] = bits[1].to_float()
		if bits.size() >= 3 and bits[2].is_valid_float():
			item["step"] = bits[2].to_float()


## Drops groups left with no children.
static func _prune(node: Dictionary) -> void:
	var kept: Array[Dictionary] = []
	for c: Dictionary in node["children"] as Array[Dictionary]:
		if c["kind"] == GROUP_KIND:
			_prune(c)
			if (c["children"] as Array[Dictionary]).is_empty():
				continue
		kept.append(c)
	node["children"] = kept


static func _join(a: String, b: String) -> String:
	return b if a == "" else "%s/%s" % [a, b]


## Every property node under `node`, depth first.
static func properties(node: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c: Dictionary in node["children"] as Array[Dictionary]:
		if c["kind"] == GROUP_KIND:
			out.append_array(properties(c))
		else:
			out.append(c)
	return out
