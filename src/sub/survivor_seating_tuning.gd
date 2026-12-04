class_name SurvivorSeatingTuning
extends Resource
## Where survivors aboard sit when the jump seats are full, and how big they are. Tuned without code.
## All positions are in the interior frame (x across, z along), on the main deck.

## Aisle slots in fill order, as (x, z). The survivors beyond the seats take these first to last, then the bodies
## after the living. Two columns clear of the map table (port) and the science station (starboard), so the way
## from the cockpit to the bulkhead hatch keeps at least the program's aisle width.
@export var aisle_slots: PackedVector2Array = PackedVector2Array([
	Vector2(0.85, -0.5), Vector2(-0.5, -0.5), Vector2(0.85, -1.4), Vector2(-0.5, -1.4),
])
## Collider of a living survivor sitting on the deck (width across, height, length along).
@export var living_size: Vector3 = Vector3(0.5, 0.9, 0.6)
## Collider of a body lying on the deck (width across, height, length along).
@export var body_size: Vector3 = Vector3(0.5, 0.35, 0.9)
## Angle of the seat's hinge when folded flush against the bulkhead, in degrees about X (deployed is 0).
@export var folded_angle_deg: float = -90.0
