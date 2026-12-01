class_name HermitCrabSpawner
extends Node3D
## A spawner that owns a few hermit crabs, each wandering slowly on the sea floor near this node: a slow wander on its
## own frequencies and phase in the horizontal plane, bounded by the roam radius. No AI and no reaction to the sub.
## Freed with its parent tile, which frees the crabs. Unreplicated: every peer builds the same crabs from the same
## seed, and positions are a pure function of elapsed time.

const WALKER: PackedScene = preload("res://src/creature/hermit_crab_walker.tscn")
## Wander amplitude as a fraction of the roam radius. Per axis, so the diagonal stays within the radius.
const HORIZONTAL_FRACTION: float = 0.7
## Angular frequency range of the wander, rad/s (slow), and the walk speed handed to the animation, 0 to 1.
const MIN_FREQ: float = 0.03
const MAX_FREQ: float = 0.1
const ANIM_SPEED: float = 0.35

var crabs: Array[CrabWalker] = []
var roam_radius: float = 3.0
## Ground height (world y) at world (x, z): a Callable (x, z) -> float, handed down from the site. Invalid: walk on the plane.
var ground: Callable = Callable()
var _freq: PackedVector2Array = PackedVector2Array()
var _phase: PackedVector2Array = PackedVector2Array()
var _time: float = 0.0


## Builds the crabs for [param def], seeded by [param seed_value]. Call once, before adding to the tree.
func setup(def: SpawnerDef, seed_value: int) -> void:
	for c: CrabWalker in crabs:
		c.free()
	crabs.clear()
	_freq.clear()
	_phase.clear()
	roam_radius = maxf(def.roam_radius, 0.5)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	for i: int in range(maxi(def.creature_count, 0)):
		_freq.append(Vector2(rng.randf_range(MIN_FREQ, MAX_FREQ), rng.randf_range(MIN_FREQ, MAX_FREQ)))
		_phase.append(Vector2(rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU)))
		var c: CrabWalker = WALKER.instantiate() as CrabWalker
		c.name = "HermitCrab_%d" % i
		crabs.append(c)
		add_child(c)
		_place(i, 0.0)
		c.set_speed(ANIM_SPEED)


## How many creatures this spawner owns.
func creature_count() -> int:
	return crabs.size()


## Position of crab [param i] (in this node's space) at [param t] seconds, on the floor plane.
func position_at(i: int, t: float) -> Vector3:
	var w: Vector2 = _freq[i]
	var p: Vector2 = _phase[i]
	var h: float = roam_radius * HORIZONTAL_FRACTION
	return Vector3(h * sin(p.x + w.x * t), 0.0, h * sin(p.y + w.y * t))


func _place(i: int, t: float) -> void:
	var base: Vector3 = global_position if is_inside_tree() else position
	GroundCreatureGuard.place(crabs[i], base, position_at(i, t), position_at(i, t + 0.5), ground)


## Advances every crab by [param delta] seconds.
func step(delta: float) -> void:
	_time += delta
	for i: int in range(crabs.size()):
		_place(i, _time)


func _process(delta: float) -> void:
	step(delta)
