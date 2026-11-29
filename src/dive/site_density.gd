class_name SiteDensity
extends Resource
## How many sites a map holds in total, as a range. Sites beyond those carrying work or help are present empty.

@export var min_sites: int = 8
@export var max_sites: int = 14


## A count inside the range that depends only on [param seed_value].
func count_for(seed_value: int) -> int:
	if max_sites <= min_sites:
		return min_sites
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([seed_value, "site_density"])
	return rng.randi_range(min_sites, max_sites)


func validate() -> Array[String]:
	var out: Array[String] = []
	if min_sites < 0:
		out.append("site density: min_sites is negative")
	if max_sites < min_sites:
		out.append("site density: max_sites %d is below min_sites %d" % [max_sites, min_sites])
	return out
