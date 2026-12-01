class_name JellySpawner
extends Node3D
## A spawner that owns a few moon jellies, each pulsing at its own random phase and drifting slowly inside the roam
## radius. Freed with its parent tile, which frees the jellies. Unreplicated: every peer builds the same jellies from
## the same seed, and drift positions are a pure function of elapsed time.

const MOON_JELLY: PackedScene = preload("res://assets/models/organics/moon_jelly/moon_jelly.tscn")
const MOON_TUNING: PulseTuning = preload("res://src/creature/moon_jelly_pulse_tuning.tres")
## Drift amplitude range as fractions of the roam radius (per axis; the vertical one is further scaled down).
const MIN_DRIFT_FRACTION: float = 0.3
const MAX_DRIFT_FRACTION: float = 0.55
const VERTICAL_SCALE: float = 0.4
## Drift angular speed range, rad/s.
const MIN_ANGULAR: float = 0.03
const MAX_ANGULAR: float = 0.09
const PULSE_INTENSITY: float = 0.4

## The jelly to spawn and the pulse tuning that drives its bones. Other jellies set these on their own spawner scene.
@export var jelly_scene: PackedScene = MOON_JELLY
@export var tuning: PulseTuning = MOON_TUNING
@export var jelly_name: String = "MoonJelly"
## How the jellies react to the sub. Flee by default; switch the tuning per spawner.
@export var avoidance: AvoidanceTuning = preload("res://src/creature/avoidance_flee_tuning.tres")

var jellies: Array[Node3D] = []
var pulses: Array[PulseModifier] = []
var roam_radius: float = 20.0
var _def: SpawnerDef = null
var _amp: PackedFloat32Array = PackedFloat32Array()
var _omega: PackedFloat32Array = PackedFloat32Array()
var _phase: PackedFloat32Array = PackedFloat32Array()
var _pulse_phase: PackedFloat32Array = PackedFloat32Array()
var _time: float = 0.0
var _avoid: SpawnerAvoidance = SpawnerAvoidance.new(null, 0)


## Builds the jellies for [param def], seeded by [param seed_value]. Call once, before adding to the tree.
func setup(def: SpawnerDef, seed_value: int) -> void:
	for j: Node3D in jellies:
		j.free()
	jellies.clear()
	pulses.clear()
	_amp.clear()
	_omega.clear()
	_phase.clear()
	_pulse_phase.clear()
	_def = def
	_avoid = SpawnerAvoidance.new(avoidance, maxi(def.creature_count, 0))
	roam_radius = maxf(def.roam_radius, 1.0)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	for i: int in range(maxi(def.creature_count, 0)):
		_amp.append(roam_radius * rng.randf_range(MIN_DRIFT_FRACTION, MAX_DRIFT_FRACTION))
		_omega.append(rng.randf_range(MIN_ANGULAR, MAX_ANGULAR))
		_phase.append(rng.randf_range(0.0, TAU))
		var pulse_phase: float = rng.randf_range(0.0, TAU)
		var j: Node3D = jelly_scene.instantiate() as Node3D
		j.name = "%s_%d" % [jelly_name, i]
		jellies.append(j)
		add_child(j)
		j.position = position_at(i, 0.0)
		_pulse_phase.append(pulse_phase)


func _ready() -> void:
	# The pulse modifier needs the skeleton in the tree, so it is attached here, not in setup().
	if not pulses.is_empty():
		return
	for i: int in range(jellies.size()):
		var pm: PulseModifier = PulseModifier.attach(jellies[i], tuning)
		if pm != null:
			pm.set_intensity(PULSE_INTENSITY)
			pm.set_phase(_pulse_phase[i])
			pulses.append(pm)


## How many creatures this spawner owns.
func creature_count() -> int:
	return jellies.size()


## Position of jelly [param i] (in this node's space) at [param t] seconds. Never farther than the roam radius.
func position_at(i: int, t: float) -> Vector3:
	var a: float = _phase[i] + _omega[i] * t
	var b: float = _phase[i] * 1.7 + _omega[i] * 0.7 * t
	var y: float = sin(b) * _amp[i] * VERTICAL_SCALE
	if _def != null:
		y = _def.clamp_local_y(y, _origin_y())
	return Vector3(cos(a) * _amp[i], y, sin(a) * _amp[i])


func _origin_y() -> float:
	return global_position.y if is_inside_tree() else position.y


## Advances every jelly's drift by [param delta] seconds. The pulse animates itself.
func step(delta: float) -> void:
	_time += delta
	var hull: SubObstacle = _avoid.hull_for(self)
	for i: int in range(jellies.size()):
		var r: Dictionary = _avoid.apply(i, position_at(i, _time), self, hull, delta)
		jellies[i].position = r["position"] as Vector3
		if i < pulses.size():
			pulses[i].set_intensity(minf(PULSE_INTENSITY * (r["speed"] as float), 1.0))


func _process(delta: float) -> void:
	step(delta)
