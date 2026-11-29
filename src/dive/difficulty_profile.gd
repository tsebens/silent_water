class_name DifficultyProfile
extends Resource
## What one difficulty step asks of composition: how deep the sites sit, how much of the map is the apex's ground,
## and how much help the dive may hold.

@export var difficulty_name: StringName = &""
## Centre of the depth distribution, 0 (surface) to 1 (deepest).
@export_range(0.0, 1.0) var depth_mean: float = 0.5
## Spread (half-width) of the distribution around the mean, 0 to 1.
@export_range(0.0, 1.0) var depth_spread: float = 0.25
## Share of the map the apex holds, 0 to 1; passed to the terrain gate unchanged.
@export_range(0.0, 1.0) var territory_share: float = 0.3
## Points for help sites.
@export var help_budget: int = 0


## A depth in 0 to 1 for a site, inside [param lo] to [param hi]. Depends only on [param seed_value].
func sample_depth(seed_value: int, lo: float = 0.0, hi: float = 1.0) -> float:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([seed_value, String(difficulty_name)])
	var d: float = depth_mean + (rng.randf() + rng.randf() - 1.0) * depth_spread
	return clampf(d, lo, hi)


func validate() -> Array[String]:
	var out: Array[String] = []
	var id: String = String(difficulty_name)
	if difficulty_name == &"":
		out.append("difficulty profile has an empty name")
	if depth_mean < 0.0 or depth_mean > 1.0:
		out.append("%s: depth_mean %.2f is outside 0 to 1" % [id, depth_mean])
	if depth_spread < 0.0 or depth_spread > 1.0:
		out.append("%s: depth_spread %.2f is outside 0 to 1" % [id, depth_spread])
	if territory_share < 0.0 or territory_share > 1.0:
		out.append("%s: territory_share %.2f is outside 0 to 1" % [id, territory_share])
	if help_budget < 0:
		out.append("%s: help_budget is negative" % id)
	return out
