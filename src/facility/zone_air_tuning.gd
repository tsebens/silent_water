class_name ZoneAirTuning
extends Resource
## Tuning of facility zone air, in breather-seconds of O2 (one person breathing for one second uses 1).

## O2 a full zone holds.
@export var zone_o2_capacity: float = 600.0
## O2 one person in the zone breathes per second.
@export var draw_per_person: float = 1.0
## O2 a zone's own plant makes per second, unless the zone sets its own.
@export var default_production: float = 0.0
## O2 restored per second to a dry zone below capacity, while the station's store has gas.
@export var refill_per_second: float = 20.0
## Store gas spent for each unit of O2 restored.
@export var gas_per_o2: float = 0.05
## At or below this the person passes out.
@export var passout_o2: float = 120.0
## At or below this the person dies.
@export var death_o2: float = 0.0
