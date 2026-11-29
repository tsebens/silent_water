class_name LineSplice
extends RefCounted
## Pure rules of splicing a broken line: how long the hold takes and whether a live splice shocks.
## A dead splice (upstream breaker off, or nothing live upstream) is safe and slower; a live one is
## faster and rolls for a shock. The roll is seeded so the host's outcome is reproducible.


static func seconds(tuning: NetworkRuntimeTuning, live: bool) -> float:
	return tuning.splice_seconds_live if live else tuning.splice_seconds_dead


## Shock severity (0..1) for one splice attempt; 0 means no shock. Never shocks a dead splice.
static func shock_severity(tuning: NetworkRuntimeTuning, live: bool, world_seed: int, line_id: int, attempt: int = 0) -> float:
	if not live:
		return 0.0
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([world_seed, line_id, attempt])
	if rng.randf() < tuning.shock_odds:
		return tuning.shock_severity
	return 0.0
