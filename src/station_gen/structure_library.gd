class_name StructureLibrary
extends Resource
## The offline libraries the generator picks from: structure shells and layout templates
## (docs/station_generation.md, "Offline work").

@export var structures: Array[StructureDef] = []
@export var layouts: Array[LayoutTemplate] = []


## Structures of [param kind].
func of_kind(kind: StringName) -> Array[StructureDef]:
	var out: Array[StructureDef] = []
	for s: StructureDef in structures:
		if s != null and s.kind == kind:
			out.append(s)
	return out


## Largest footprint area among structures of [param kind] (m²); 0 when there are none.
func largest_area_m2(kind: StringName) -> float:
	var best: float = 0.0
	for s: StructureDef in of_kind(kind):
		best = maxf(best, s.area_m2())
	return best


## Largest centre-to-corner distance among structures of [param kind] (m); 0 when there are none.
func largest_half_diagonal_m(kind: StringName) -> float:
	var best: float = 0.0
	for s: StructureDef in of_kind(kind):
		best = maxf(best, s.half_diagonal_m())
	return best


## The structure with [param structure_id], or null.
func structure(structure_id: StringName) -> StructureDef:
	for s: StructureDef in structures:
		if s != null and s.id == structure_id:
			return s
	return null


## The layout template with [param layout_id], or null.
func layout(layout_id: StringName) -> LayoutTemplate:
	for l: LayoutTemplate in layouts:
		if l != null and l.id == layout_id:
			return l
	return null


## Problems across the library: every entry's own, repeated ids, and fit-table entries naming a missing template
## or one for another kind. Empty when fine.
func problems() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var seen: Dictionary = {}
	for s: StructureDef in structures:
		if s == null:
			out.append("null structure")
			continue
		out.append_array(s.problems())
		if seen.has(s.id):
			out.append("repeated structure id %s" % s.id)
		seen[s.id] = true
	seen.clear()
	for l: LayoutTemplate in layouts:
		if l == null:
			out.append("null layout")
			continue
		out.append_array(l.problems())
		if seen.has(l.id):
			out.append("repeated layout id %s" % l.id)
		seen[l.id] = true
	for s: StructureDef in structures:
		if s == null:
			continue
		for layout_id: StringName in s.layouts:
			var l: LayoutTemplate = layout(layout_id)
			if l == null:
				out.append("%s: fits unknown layout %s" % [s.id, layout_id])
			elif l.kind != s.kind:
				out.append("%s: fits layout %s of another kind" % [s.id, layout_id])
	return out
