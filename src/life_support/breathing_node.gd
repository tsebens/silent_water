class_name BreathingNode
extends Node
## Which air a person breathes, and how long it will last them. Polls for the supply:
## the worn suit's tank while it has air, else the facility zone they stand in, else the cabin's. From it the host estimates
## seconds until the person passes out and then seconds from passing out to death;
## both are INF when the net O2 rate is zero or less. The host owns it and
## replicates the estimate (snapshots, and a full one to each joining peer). Child
## of a [Player]; it changes nothing about how the crew behave.

const GROUP: StringName = &"breathing_nodes"
const SNAPSHOT_INTERVAL: float = 0.25
const DEFAULT_PARAMS: String = "res://src/life_support/breathing_params.tres"

@export var params: BreathingParams
## Test seam: behave as a client even where the peer is offline (offline counts as host).
var simulate_client: bool = false
## Test seam: read the cabin air from here instead of the group's readouts.
var readouts_override: LifeSupportReadouts
## Where facility zone air is read from, set by whoever owns the facility. Null outside one.
var zone_air: ZoneAir
## Test seam: this person's id instead of the parent's name.
var crew_id_override: int = -1

## Seconds until passing out, then seconds from passing out to death.
var seconds_to_passout: float = INF
var seconds_to_death: float = INF
## Kind of the supply now breathed (&"suit", &"cabin"), or empty with none.
var supply_kind: StringName = &""
var supply: AirSupply
var _timer: float = 0.0


func _enter_tree() -> void:
	set_multiplayer_authority(1)


func _ready() -> void:
	if params == null:
		params = load(DEFAULT_PARAMS) as BreathingParams
	add_to_group(GROUP)
	if is_inside_tree():
		Net.peer_joined.connect(_on_peer_joined)


func crew_id() -> int:
	if crew_id_override >= 0:
		return crew_id_override
	var p: Node = get_parent()
	return p.name.to_int() if p != null else 0


func _is_host() -> bool:
	return not simulate_client and (not is_inside_tree() or multiplayer.is_server())


func _online() -> bool:
	return is_inside_tree() and Net.is_online()


func _physics_process(delta: float) -> void:
	if not _is_host():
		return
	refresh()
	if _online():
		_timer += delta
		if _timer >= SNAPSHOT_INTERVAL:
			_timer = 0.0
			_rpc_snapshot.rpc(snapshot())


## Host: re-chooses the supply and recomputes the estimate.
func refresh() -> void:
	supply = choose_supply()
	supply_kind = supply.kind() if supply != null else &""
	recompute()


## The suit's tank when a suit with air is worn by this person, else the cabin's
## (null when there is no cabin air to read).
func choose_supply() -> AirSupply:
	if is_inside_tree():
		for n: Node in get_tree().get_nodes_in_group(DiveSuit.GROUP):
			var suit: DiveSuit = n as DiveSuit
			if suit.wearer() == crew_id() and suit.model != null and suit.model.protects():
				return SuitAirSupply.new(suit.model, params)
	if zone_air != null:
		var zone: StringName = zone_air.zone_of_person(crew_id())
		if zone != &"":
			return ZoneAirSupply.new(zone_air, zone)
	var r: LifeSupportReadouts = readouts_override
	if r == null and is_inside_tree():
		r = get_tree().get_first_node_in_group(LifeSupportReadouts.GROUP) as LifeSupportReadouts
	return CabinAirSupply.new(r, params) if r != null else null


func recompute() -> void:
	if supply == null:
		seconds_to_passout = INF
		seconds_to_death = INF
		return
	var rate: float = supply.net_rate()
	if rate <= 0.0:
		seconds_to_passout = INF
		seconds_to_death = INF
		return
	seconds_to_passout = maxf(supply.current_o2() - supply.passout_o2(), 0.0) / rate
	var gap: float = supply.passout_o2() - supply.death_o2()
	var spent: float = maxf(supply.passout_o2() - supply.current_o2(), 0.0)
	seconds_to_death = maxf(gap - spent, 0.0) / rate


func snapshot() -> Dictionary:
	return {"passout": seconds_to_passout, "death": seconds_to_death, "kind": supply_kind}


func apply_snapshot(snap: Dictionary) -> void:
	seconds_to_passout = float(snap["passout"])
	seconds_to_death = float(snap["death"])
	supply_kind = StringName(snap["kind"])


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_snapshot(snap: Dictionary) -> void:
	apply_snapshot(snap)


func _on_peer_joined(peer_id: int) -> void:
	if _is_host() and _online():
		_rpc_snapshot.rpc_id(peer_id, snapshot())
