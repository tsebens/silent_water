class_name SurvivorPayout
extends RefCounted
## The payout rule for a rescue: a survivor brought up alive pays the full amount, a
## body pays [member SurvivorPayoutTuning.body_fraction] of it. A pure model.


## Total payout for [param alive] survivors and [param bodies] bodies.
static func total(alive: int, bodies: int, tuning: SurvivorPayoutTuning = null) -> float:
	var t: SurvivorPayoutTuning = tuning if tuning != null else SurvivorPayoutTuning.new()
	var full: float = t.full_amount
	return maxi(alive, 0) * full + maxi(bodies, 0) * full * t.body_fraction
