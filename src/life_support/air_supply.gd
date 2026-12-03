class_name AirSupply
extends RefCounted
## What a breathing node reads: one source of air a person can breathe from.
## O2 is counted in breather-seconds (one person breathing for one second uses 1),
## so every supply shares one unit with its thresholds.

## Short name of the kind of supply ("suit", "cabin").
func kind() -> StringName:
	return &""


## O2 left, in breather-seconds.
func current_o2() -> float:
	return 0.0


## At or below this the person passes out.
func passout_o2() -> float:
	return 0.0


## At or below this the person dies.
func death_o2() -> float:
	return 0.0


## Consumers' draw minus production, in breather-seconds per second.
func net_rate() -> float:
	return 0.0
