class_name AnglerfishSpawner
extends Node3D
## A spawner that owns a few anglerfish, each roaming near this node: a slow wander on its own frequencies and phase,
## bounded by the roam radius. Not a [School]. Freed with its parent tile, which frees the fish. Unreplicated: every
## peer builds the same fish from the same seed, and positions are a pure function of elapsed time.

const SWIMMER: PackedScene = preload("res://src/creature/anglerfish_swimmer.tscn")
## Wander amplitudes as fractions of the roam radius. Their squares sum to under 1, so the fish stays inside it.
const HORIZONTAL_FRACTION: float = 0.65
const VERTICAL_FRACTION: float = 0.2
## Angular frequency range of the wander, rad/s, and the swim speed handed to the animation.
const MIN_FREQ: float = 0.15
const MAX_FREQ: float = 0.45
const ANIM_SPEED: float = 0.25

var fish: Array[AnglerfishSwimmer] = []
## How these fish react to the sub. Flee by default; switch the tuning per spawner.
@export var avoidance: AvoidanceTuning = preload("res://src/creature/avoidance_flee_tuning.tres")

var roam_radius: float = 4.0
var _freq: PackedVector3Array = PackedVector3Array()
var _phase: PackedVector3Array = PackedVector3Array()
var _time: float = 0.0
var _avoid: SpawnerAvoidance = SpawnerAvoidance.new(null, 0)


## Builds the fish for [param def], seeded by [param seed_value]. Call once, before adding to the tree.
func setup(def: SpawnerDef, seed_value: int) -> void:
	for f: AnglerfishSwimmer in fish:
		f.free()
	fish.clear()
	_avoid = SpawnerAvoidance.new(avoidance, maxi(def.creature_count, 0))
	_freq.clear()
	_phase.clear()
	roam_radius = maxf(def.roam_radius, 0.5)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	for i: int in range(maxi(def.creature_count, 0)):
		_freq.append(Vector3(rng.randf_range(MIN_FREQ, MAX_FREQ), rng.randf_range(MIN_FREQ, MAX_FREQ), rng.randf_range(MIN_FREQ, MAX_FREQ)))
		_phase.append(Vector3(rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU)))
		var f: AnglerfishSwimmer = SWIMMER.instantiate() as AnglerfishSwimmer
		f.name = "Anglerfish_%d" % i
		fish.append(f)
		add_child(f)
		_place(i, 0.0, 0.0, null)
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


func _place(i: int, t: float, dt: float, hull: SubObstacle) -> void:
	var p: Vector3 = position_at(i, t)
	var r: Dictionary = _avoid.apply(i, p, self, hull, dt)
	var shown: Vector3 = r["position"] as Vector3
	var ahead: Vector3 = position_at(i, t + 0.5) + (shown - p)
	var f: AnglerfishSwimmer = fish[i]
	f.position = shown
	f.set_speed(ANIM_SPEED * (r["speed"] as float))
	var d: Vector3 = ahead - shown
	if d.length_squared() > 0.000001:
		f.look_at_from_position(shown, shown + d, Vector3.UP, true)
		f.position = shown  # look_at_from_position moves in world space; keep the spawner-local place


## Advances every fish by [param delta] seconds.
func step(delta: float) -> void:
	_time += delta
	var hull: SubObstacle = _avoid.hull_for(self)
	for i: int in range(fish.size()):
		_place(i, _time, delta, hull)


func _process(delta: float) -> void:
	step(delta)
