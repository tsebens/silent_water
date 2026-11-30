class_name NetworkPictureTuning
extends Resource
## Numbers of the network picture on the holograms: how far a frozen contact dims and how long that takes.

## Brightness (0..1) a frozen contact never falls below; it is never removed.
@export_range(0.0, 1.0, 0.01) var floor_intensity: float = 0.25
## Seconds after disconnection for a contact to fall from full brightness to the floor.
@export var fall_time_s: float = 600.0
## Contacts kept per subnetwork; the oldest is dropped past this.
@export var max_contacts_per_subnetwork: int = 128


## Brightness of a contact [param age_s] seconds into the frozen picture (1 fresh, [member floor_intensity] at most faded).
func intensity(age_s: float) -> float:
	if fall_time_s <= 0.0:
		return floor_intensity
	return lerpf(1.0, floor_intensity, clampf(age_s / fall_time_s, 0.0, 1.0))
