class_name BreathingParams
extends Resource
## Thresholds of the breathing node, in breather-seconds of O2 (see [AirSupply]).
## Death sits below passing out, so the gap divided by the net rate is the time
## spent unconscious.

## Cabin air: passing out at this much reserve left, death at [member cabin_death_o2].
@export var cabin_passout_o2: float = 120.0
@export var cabin_death_o2: float = 0.0
## Suit tank: passing out when the air is spent, death this much below it.
@export var suit_passout_o2: float = 0.0
@export var suit_death_o2: float = -60.0
