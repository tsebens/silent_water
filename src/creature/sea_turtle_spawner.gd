class_name SeaTurtleSpawner
extends Node3D
## A spawner that owns one or two sea turtles cruising a few metres above the floor, each on its own slow looping path
## within the roam radius and starting at a random phase. Freed with its parent tile, which frees the turtles.
## Unreplicated: every peer builds the same turtles from the same seed, and positions are a pure function of
## elapsed time.

const SWIMMER: PackedScene = preload("res://src/creature/sea_turtle_swimmer.tscn")
## Path half-extent as a fraction of the roam radius. The path is a Lissajous curve, so its farthest point is
## this times sqrt(2), kept under 1.
const PATH_FRACTION: float = 0.65
## Angular rate range of each axis, rad/s.
const MIN_RATE: float = 0.04
const MAX_RATE: float = 0.09
## Height above the spawner origin (the floor), metres, and its slow bob.
const CRUISE_HEIGHT: float = 3.0
const BOB: float = 0.5
const ANIM_SPEED: float = 0.5
## Turn rate (rad/s) that maps to a full bank.
const FULL_TURN: float = 0.3

var turtles: Array[SeaTurtleSwimmer] = []
## How this species reacts to the sub. Switch per species by assigning another tuning.
@export var avoidance_tuning: AvoidanceTuning = preload("res://src/creature/avoidance_flee_tuning.tres"):
	set(value):
		avoidance_tuning = value
		_avoidance.tuning = value
		_avoidance.reset()
var _avoidance: SwimmerAvoidance = SwimmerAvoidance.new(avoidance_tuning)
var roam_radius: float = 20.0
var _rate_x: PackedFloat32Array = PackedFloat32Array()
var _rate_z: PackedFloat32Array = PackedFloat32Array()
var _phase_x: PackedFloat32Array = PackedFloat32Array()
var _phase_z: PackedFloat32Array = PackedFloat32Array()
var _bob_phase: PackedFloat32Array = PackedFloat32Array()
var _time: float = 0.0


## Builds the turtles for [param def], seeded by [param seed_value]. Call once, before adding to the tree.
func setup(def: SpawnerDef, seed_value: int) -> void:
	for tur: SeaTurtleSwimmer in turtles:
		tur.free()
	turtles.clear()
	_rate_x.clear()
	_rate_z.clear()
	_phase_x.clear()
	_phase_z.clear()
	_bob_phase.clear()
	roam_radius = maxf(def.roam_radius, 1.0)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	for i: int in range(maxi(def.creature_count, 0)):
		_rate_x.append(rng.randf_range(MIN_RATE, MAX_RATE))
		_rate_z.append(rng.randf_range(MIN_RATE, MAX_RATE))
		_phase_x.append(rng.randf_range(0.0, TAU))
		_phase_z.append(rng.randf_range(0.0, TAU))
		_bob_phase.append(rng.randf_range(0.0, TAU))
		var tur: SeaTurtleSwimmer = SWIMMER.instantiate() as SeaTurtleSwimmer
		tur.name = "SeaTurtle_%d" % i
		turtles.append(tur)
		add_child(tur)
		_place(i, 0.0)
		tur.set_speed(ANIM_SPEED)


## How many creatures this spawner owns.
func creature_count() -> int:
	return turtles.size()


## Position of turtle [param i] (in this node's space) at [param t] seconds.
func position_at(i: int, t: float) -> Vector3:
	var ext: float = roam_radius * PATH_FRACTION
	return Vector3(
		ext * sin(_phase_x[i] + _rate_x[i] * t),
		CRUISE_HEIGHT + BOB * sin(_bob_phase[i] + 0.3 * t),
		ext * cos(_phase_z[i] + _rate_z[i] * t))


func _place(i: int, t: float, dt: float = 0.0) -> void:
	var nat: Vector3 = position_at(i, t)
	var av: Dictionary = _avoidance.displace(self, i, nat, dt)
	var p: Vector3 = av["position"] as Vector3
	var ahead: Vector3 = position_at(i, t + 1.0) - nat + p + (av["velocity"] as Vector3)
	var tur: SeaTurtleSwimmer = turtles[i]
	tur.position = p
	var d: Vector3 = ahead - p
	tur.set_speed(ANIM_SPEED * (av["speed"] as float))
	d.y = 0.0
	if d.length_squared() > 0.000001:
		var before: Vector3 = tur.basis.z
		tur.look_at_from_position(p, p + d, Vector3.UP, true)
		tur.position = p  # look_at_from_position moves in world space; keep the spawner-local place
		var yaw: float = before.signed_angle_to(tur.basis.z, Vector3.UP)
		tur.set_turn(clampf(yaw / FULL_TURN, -1.0, 1.0))


## Advances every turtle by [param delta] seconds.
func step(delta: float) -> void:
	_time += delta
	for i: int in range(turtles.size()):
		_place(i, _time, delta)


func _process(delta: float) -> void:
	step(delta)
