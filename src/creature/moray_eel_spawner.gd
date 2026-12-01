class_name MorayEelSpawner
extends Node3D
## A spawner that owns a few moray eels, each roaming near this node: a slow wander on its own frequencies and phase,
## bounded by the roam radius. Not a [School]. Freed with its parent tile, which frees the fish. Unreplicated: every
## peer builds the same fish from the same seed, and positions are a pure function of elapsed time.

const SWIMMER: PackedScene = preload("res://src/creature/moray_eel_swimmer.tscn")
## Wander amplitudes as fractions of the roam radius. Their squares sum to under 1, so the fish stays inside it.
const HORIZONTAL_FRACTION: float = 0.65
const VERTICAL_FRACTION: float = 0.2
## Angular frequency range of the wander, rad/s, and the swim speed handed to the animation.
const MIN_FREQ: float = 0.15
const MAX_FREQ: float = 0.45
const ANIM_SPEED: float = 0.3

var fish: Array[MorayEelSwimmer] = []
## How this species reacts to the sub. Switch per species by assigning another tuning.
@export var avoidance_tuning: AvoidanceTuning = preload("res://src/creature/avoidance_flee_tuning.tres"):
	set(value):
		avoidance_tuning = value
		_avoidance.tuning = value
		_avoidance.reset()
var _avoidance: SwimmerAvoidance = SwimmerAvoidance.new(avoidance_tuning)
var roam_radius: float = 4.0
var _freq: PackedVector3Array = PackedVector3Array()
var _phase: PackedVector3Array = PackedVector3Array()
var _time: float = 0.0


## Builds the fish for [param def], seeded by [param seed_value]. Call once, before adding to the tree.
func setup(def: SpawnerDef, seed_value: int) -> void:
	for f: MorayEelSwimmer in fish:
		f.free()
	fish.clear()
	_freq.clear()
	_phase.clear()
	roam_radius = maxf(def.roam_radius, 0.5)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	for i: int in range(maxi(def.creature_count, 0)):
		_freq.append(Vector3(rng.randf_range(MIN_FREQ, MAX_FREQ), rng.randf_range(MIN_FREQ, MAX_FREQ), rng.randf_range(MIN_FREQ, MAX_FREQ)))
		_phase.append(Vector3(rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU)))
		var f: MorayEelSwimmer = SWIMMER.instantiate() as MorayEelSwimmer
		f.name = "MorayEel_%d" % i
		fish.append(f)
		add_child(f)
		_place(i, 0.0)
		f.set_speed(ANIM_SPEED)


## How many creatures this spawner owns.
func creature_count() -> int:
	return fish.size()


## Position of fish [param i] (in this node's space) at [param t] seconds.
func position_at(i: int, t: float) -> Vector3:
	var w: Vector3 = _freq[i]
	var p: Vector3 = _phase[i]
	var h: float = roam_radius * HORIZONTAL_FRACTION
	return Vector3(
		h * sin(p.x + w.x * t),
		roam_radius * VERTICAL_FRACTION * sin(p.y + w.y * t),
		h * sin(p.z + w.z * t))


func _place(i: int, t: float, dt: float = 0.0) -> void:
	var nat: Vector3 = position_at(i, t)
	var av: Dictionary = _avoidance.displace(self, i, nat, dt)
	var p: Vector3 = av["position"] as Vector3
	var ahead: Vector3 = position_at(i, t + 0.5) - nat + p + (av["velocity"] as Vector3)
	var f: MorayEelSwimmer = fish[i]
	f.position = p
	var d: Vector3 = ahead - p
	f.set_speed(ANIM_SPEED * (av["speed"] as float))
	if d.length_squared() > 0.000001:
		f.look_at_from_position(p, p + d, Vector3.UP, true)
		f.position = p  # look_at_from_position moves in world space; keep the spawner-local place


## Advances every fish by [param delta] seconds.
func step(delta: float) -> void:
	_time += delta
	for i: int in range(fish.size()):
		_place(i, _time, delta)


func _process(delta: float) -> void:
	step(delta)
