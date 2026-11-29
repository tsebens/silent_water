@tool
class_name TerrainLabSeed
extends RefCounted
## The seed shown in the Terrain Lab: editable as text, randomized from an injected RNG.

const MAX_SEED: int = 2147483647

var value: int = 0


## Sets the seed. Returns false (and keeps the old value) when it is outside 0..MAX_SEED.
func set_value(v: int) -> bool:
	if v < 0 or v > MAX_SEED:
		return false
	value = v
	return true


## Parses text typed by the user. Returns false and keeps the old value when it is not a whole
## number in range.
func parse(text: String) -> bool:
	var t: String = text.strip_edges()
	if t == "" or not t.is_valid_int() or t.length() > 11:
		return false
	return set_value(t.to_int())


## Picks a new seed from `rng` (a fresh randomized one when null) and returns it.
func randomize_seed(rng: RandomNumberGenerator = null) -> int:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	value = rng.randi() % (MAX_SEED + 1)
	return value
