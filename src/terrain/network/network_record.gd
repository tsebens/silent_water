class_name NetworkRecord
extends Resource
## The plain-data output of the network layout stage. Deterministic: every peer builds the same record.

@export var junctions: Array[NetworkJunction] = []
@export var lines: Array[NetworkLine] = []
@export var sources: Array[NetworkSource] = []
@export var bindings: Array[NetworkBinding] = []
## Site id (StringName) to the id of the field junction serving it. Not in the digest: it follows from the layout.
@export var site_junctions: Dictionary = {}


## The junction with this id, or null.
func junction(id: int) -> NetworkJunction:
	for j: NetworkJunction in junctions:
		if j.id == id:
			return j
	return null


## The line with this id, or null.
func line(id: int) -> NetworkLine:
	for l: NetworkLine in lines:
		if l.id == id:
			return l
	return null


## A stable digest of every field, for peer-divergence tests. Equal records give equal digests.
func digest() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for j: NetworkJunction in junctions:
		parts.append(j.canonical())
	for l: NetworkLine in lines:
		parts.append(l.canonical())
	for s: NetworkSource in sources:
		parts.append(s.canonical())
	for b: NetworkBinding in bindings:
		parts.append(b.canonical())
	return "\n".join(parts).sha256_text()
