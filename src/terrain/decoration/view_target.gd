class_name ViewTarget
extends Resource
## One written target for a typical view from the sub: how many of something should be in sight, within the view
## distance, at a place in a given depth band and biome. The census ([Census]) measures it; nothing here tunes anything.

enum Metric {
	## Placed props (cover: corals, sponges, kelp, urchins).
	PROPS,
	## Placed spawners (groups of fish, jellies, a lone shark or turtle).
	GROUPS,
}

## Short words for the report, e.g. "coral cover".
@export var label: String = ""
## Depth band (name from [DepthBands]) of the seabed under the sample point.
@export var band: StringName = &""
## Biome id the sample point must be in (its dominant biome). Empty means any.
@export var biome: StringName = &""
@export var metric: Metric = Metric.PROPS
## Entry ids counted. Empty counts every entry of the metric's kind.
@export var entries: Array[StringName] = []
## The count in view must be at least this ...
@export var min_count: int = 0
## ... and at most this (-1 for no upper limit).
@export var max_count: int = -1


func applies_to(p_band: StringName, p_biome: StringName) -> bool:
	return p_band == band and (biome == &"" or p_biome == biome)


func is_met(count: int) -> bool:
	return count >= min_count and (max_count < 0 or count <= max_count)
