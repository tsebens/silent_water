class_name OctopusSpawner
extends Node3D
## A spawner that owns a few octopuses, each wandering slowly on the sea floor near this node: a slow wander on its own
## frequencies and phase in the horizontal plane, bounded by the roam radius. The [OctopusMover] on each octopus does the
## arms and the crawl. It pushes out of the sub's hull and flees a little. Freed with its parent tile, which frees the octopuses.
## Unreplicated: every peer builds the same octopuses from the same seed, and positions are a pure function of elapsed time.

const OCTOPUS: PackedScene = preload("res://assets/models/organics/octopus/octopus.tscn")
## Wander amplitude as a fraction of the roam radius. Per axis, so the diagonal stays within the radius.
const HORIZONTAL_FRACTION: float = 0.7
## Angular frequency range of the wander, rad/s (slow), and the crawl amount handed to the mover, 0 to 1.
const MIN_FREQ: float = 0.03
const MAX_FREQ: float = 0.1
const CRAWL: float = 0.4

var octopuses: Array[Node3D] = []
var movers: Array[OctopusMover] = []
var roam_radius: float = 4.0
var _freq: PackedVector2Array = PackedVector2Array()
var _phase: PackedVector2Array = PackedVector2Array()
var _time: float = 0.0
## Hull push-out and a short flee from the sub (#1952). No sub in the scene: no effect.
var avoidance: CrawlerAvoidance = CrawlerAvoidance.new(true)


## Builds the octopuses for [param def], seeded by [param seed_value]. Call once, before adding to the tree.
func setup(def: SpawnerDef, seed_value: int) -> void:
	for o: Node3D in octopuses:
		o.free()
	octopuses.clear()
	movers.clear()
	avoidance.reset()
	_freq.clear()
	_phase.clear()
	roam_radius = maxf(def.roam_radius, 0.5)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	for i: int in range(maxi(def.creature_count, 0)):
		_freq.append(Vector2(rng.randf_range(MIN_FREQ, MAX_FREQ), rng.randf_range(MIN_FREQ, MAX_FREQ)))
		_phase.append(Vector2(rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU)))
		var o: Node3D = OCTOPUS.instantiate() as Node3D
		o.name = "Octopus_%d" % i
		octopuses.append(o)
		add_child(o)
		var m: OctopusMover = OctopusMover.attach(o)
		if m != null:
			m.set_crawl(CRAWL)
			movers.append(m)
		_place(i, 0.0)


## How many creatures this spawner owns.
func creature_count() -> int:
	return octopuses.size()


## Position of octopus [param i] (in this node's space) at [param t] seconds, on the floor plane.
func position_at(i: int, t: float) -> Vector3:
	var w: Vector2 = _freq[i]
	var p: Vector2 = _phase[i]
	var h: float = roam_radius * HORIZONTAL_FRACTION
	return Vector3(h * sin(p.x + w.x * t), 0.0, h * sin(p.y + w.y * t))


func _place(i: int, t: float, dt: float = 0.0) -> void:
	var p: Vector3 = position_at(i, t)
	var ahead: Vector3 = position_at(i, t + 0.5)
	var o: Node3D = octopuses[i]
	if is_inside_tree():
		var r: Dictionary = avoidance.step(get_tree(), i, to_global(p), dt)
		p = to_local(r["position"] as Vector3)
		if i < movers.size():
			movers[i].set_crawl(minf(CRAWL * (r["speed"] as float), 1.0))
	o.position = p
	var d: Vector3 = ahead - p
	if d.length_squared() > 0.000001:
		o.look_at_from_position(p, p + d, Vector3.UP, true)
		o.position = p  # look_at_from_position moves in world space; keep the spawner-local place


## Advances every octopus by [param delta] seconds.
func step(delta: float) -> void:
	_time += delta
	for i: int in range(octopuses.size()):
		_place(i, _time, delta)


func _process(delta: float) -> void:
	step(delta)
