class_name ZoneAir
extends RefCounted
## O2 in each facility zone. People breathe it down, a dry zone is refilled from the station's
## [FacilityGasStore], and a flooded zone holds none. Plain data, so it replicates with the flood
## state as one Dictionary ([method to_dict], [method from_dict]).

## Zone id -> O2 in breather-seconds.
var o2: Dictionary = {}
## Person id -> zone id they stand in.
var people: Dictionary = {}
## Zone id -> O2 made per second, where it differs from the tuning's default.
var production: Dictionary = {}
var tuning: ZoneAirTuning = ZoneAirTuning.new()


static func create(zone_ids: Array, t: ZoneAirTuning = null) -> ZoneAir:
	var a: ZoneAir = ZoneAir.new()
	if t != null:
		a.tuning = t
	for z: Variant in zone_ids:
		a.o2[String(z)] = a.tuning.zone_o2_capacity
	return a


func o2_of(zone: StringName) -> float:
	return o2.get(String(zone), 0.0)


func place(person: int, zone: StringName) -> void:
	if zone == &"":
		people.erase(person)
	else:
		people[person] = String(zone)


func zone_of_person(person: int) -> StringName:
	return StringName(people.get(person, ""))


func occupants(zone: StringName) -> int:
	var n: int = 0
	for p: Variant in people:
		if people[p] == String(zone):
			n += 1
	return n


func production_of(zone: StringName) -> float:
	return production.get(String(zone), tuning.default_production)


## Occupants' draw minus the zone's production, in breather-seconds per second.
func net_rate(zone: StringName) -> float:
	return occupants(zone) * tuning.draw_per_person - production_of(zone)


## Advances every zone by [param delta]: occupants draw, production adds, a flooded zone empties, and a
## dry zone below capacity is refilled from [param store] (may be null for no refill).
func step(delta: float, zones: FloodZones, store: FacilityGasStore) -> void:
	for z: Variant in o2.keys():
		var zone: StringName = StringName(z)
		if zones != null and zones.is_flooded(zone):
			o2[z] = 0.0
			continue
		var v: float = o2[z] - net_rate(zone) * delta
		var room: float = tuning.zone_o2_capacity - v
		if store != null and room > 0.0 and tuning.refill_per_second > 0.0:
			var want: float = minf(room, tuning.refill_per_second * delta)
			var per: float = maxf(tuning.gas_per_o2, 0.0000001)
			v += store.draw(want * per) / per
		o2[z] = clampf(v, 0.0, tuning.zone_o2_capacity)


func to_dict() -> Dictionary:
	return {"o2": o2.duplicate(), "people": people.duplicate(), "production": production.duplicate()}


static func from_dict(d: Dictionary, t: ZoneAirTuning = null) -> ZoneAir:
	var a: ZoneAir = ZoneAir.new()
	if t != null:
		a.tuning = t
	a.o2 = (d.get("o2", {}) as Dictionary).duplicate()
	a.people = (d.get("people", {}) as Dictionary).duplicate()
	a.production = (d.get("production", {}) as Dictionary).duplicate()
	return a
