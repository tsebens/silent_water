class_name SharkSpawner
extends Node3D
## A spawner that owns a few sharks, each circling this node at its own radius, speed and phase. Not a [School]:
## sharks do not school. Freed with its parent tile, which frees the sharks. Unreplicated: every peer builds the
## same sharks from the same seed, and positions are a pure function of elapsed time.

const SWIMMER: PackedScene = preload("res://src/creature/shark_swimmer.tscn")
## Orbit radius range as fractions of the roam radius. The vertical wander is a further fraction.
const MIN_ORBIT_FRACTION: float = 0.3
const MAX_ORBIT_FRACTION: float = 0.8
const HEIGHT_FRACTION: float = 0.1
## Angular speed range, rad/s, and the swim speed handed to the animation.
const MIN_ANGULAR: float = 0.03
const MAX_ANGULAR: float = 0.07
const ANIM_SPEED: float = 0.5

var sharks: Array[SharkSwimmer] = []
## How this species reacts to the sub. Switch per species by assigning another tuning.
@export var avoidance_tuning: AvoidanceTuning = preload("res://src/creature/avoidance_curious_tuning.tres"):
	set(value):
		avoidance_tuning = value
		_avoidance.tuning = value
		_avoidance.reset()
var _avoidance: SwimmerAvoidance = SwimmerAvoidance.new(avoidance_tuning)
var roam_radius: float = 20.0
var _orbit: PackedFloat32Array = PackedFloat32Array()
var _omega: PackedFloat32Array = PackedFloat32Array()
var _phase: PackedFloat32Array = PackedFloat32Array()
var _bob_phase: PackedFloat32Array = PackedFloat32Array()
var _time: float = 0.0


## Builds the sharks for [param def], seeded by [param seed_value]. Call once, before adding to the tree.
func setup(def: SpawnerDef, seed_value: int) -> void:
	for s: SharkSwimmer in sharks:
		s.free()
	sharks.clear()
	_orbit.clear()
	_omega.clear()
	_phase.clear()
	_bob_phase.clear()
	roam_radius = maxf(def.roam_radius, 1.0)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	for i: int in range(maxi(def.creature_count, 0)):
		_orbit.append(roam_radius * rng.randf_range(MIN_ORBIT_FRACTION, MAX_ORBIT_FRACTION))
		var dir: float = 1.0 if rng.randf() < 0.5 else -1.0
		_omega.append(dir * rng.randf_range(MIN_ANGULAR, MAX_ANGULAR))
		_phase.append(rng.randf_range(0.0, TAU))
		_bob_phase.append(rng.randf_range(0.0, TAU))
		var s: SharkSwimmer = SWIMMER.instantiate() as SharkSwimmer
		s.name = "Shark_%d" % i
		sharks.append(s)
		add_child(s)
		_place(i, 0.0)
		s.set_speed(ANIM_SPEED)


## How many creatures this spawner owns.
func creature_count() -> int:
	return sharks.size()


## Position of shark [param i] (in this node's space) at [param t] seconds.
func position_at(i: int, t: float) -> Vector3:
	var a: float = _phase[i] + _omega[i] * t
	var h: float = roam_radius * HEIGHT_FRACTION * sin(_bob_phase[i] + 0.2 * t)
	return Vector3(cos(a) * _orbit[i], h, sin(a) * _orbit[i])


func _place(i: int, t: float, dt: float = 0.0) -> void:
	var nat: Vector3 = position_at(i, t)
	var av: Dictionary = _avoidance.displace(self, i, nat, dt)
	var p: Vector3 = av["position"] as Vector3
	var ahead: Vector3 = position_at(i, t + 1.0) - nat + p + (av["velocity"] as Vector3)
	var s: SharkSwimmer = sharks[i]
	s.position = p
	var d: Vector3 = ahead - p
	s.set_speed(ANIM_SPEED * (av["speed"] as float))
	if d.length_squared() > 0.000001:
		s.look_at_from_position(p, p + d, Vector3.UP, true)
		s.position = p  # look_at_from_position moves in world space; keep the spawner-local place


## Advances every shark by [param delta] seconds.
func step(delta: float) -> void:
	_time += delta
	for i: int in range(sharks.size()):
		_place(i, _time, delta)


func _process(delta: float) -> void:
	step(delta)
