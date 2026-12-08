@tool
class_name WearProfile
extends Resource
## How a kind of surface wears, shared by every [MaskedRoleMaterial] that points at it (docs/palette.md, "Masked
## roles"): the surface it wears through to and the wear shader's knobs. One profile, many assets: an edit here reaches
## each of them at once, in the editor and in the game. What stays on an asset's own material is what belongs to the
## asset: its maps and its roles.

## The surface a class wears through to (bare metal under paint): a role's swatch and finish. Empty turns wear off.
@export var worn_role: StringName = &"":
	set(v):
		worn_role = v
		emit_changed()
## How much each class wears, 0 (never: rubber, glass, lamps) to 1, in the standard class order
## ([enum MaskedRoleMaterial.Class]): base, soft, accent, identity, marking, glass, lamp. A class past the list wears
## fully.
@export var gains: Array[float] = []:
	set(v):
		gains = v
		emit_changed()
## Edge-map value where wear starts.
@export_range(0.0, 1.0) var edge_lo: float = 0.15:
	set(v):
		edge_lo = v
		emit_changed()
## Edge-map value where wear is full.
@export_range(0.0, 1.0) var edge_hi: float = 0.55:
	set(v):
		edge_hi = v
		emit_changed()
@export_range(0.0, 1.0) var edge_strength: float = 1.0:
	set(v):
		edge_strength = v
		emit_changed()
## Wear everywhere, before edges.
@export_range(0.0, 1.0) var base_wear: float = 0.0:
	set(v):
		base_wear = v
		emit_changed()
## How far occlusion holds wear back.
@export_range(0.0, 1.0) var ao_protects: float = 0.6:
	set(v):
		ao_protects = v
		emit_changed()
## How much the baked occlusion darkens the surface colour.
@export_range(0.0, 1.0) var ao_darken: float = 0.5:
	set(v):
		ao_darken = v
		emit_changed()
## Optional greyscale noise that makes the wear patchy.
@export var breakup: Texture2D:
	set(v):
		breakup = v
		emit_changed()
## Breakup repeats per UV unit.
@export var breakup_scale: float = 10.0:
	set(v):
		breakup_scale = v
		emit_changed()
@export_range(0.0, 1.0) var breakup_strength: float = 0.0:
	set(v):
		breakup_strength = v
		emit_changed()


## How much class `index` wears: its entry in [member gains] held to 0..1, or fully for a class past the list.
func gain(index: int) -> float:
	return clampf(gains[index], 0.0, 1.0) if index >= 0 and index < gains.size() else 1.0
