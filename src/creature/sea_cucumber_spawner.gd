class_name SeaCucumberSpawner
extends Node3D
## A spawner that owns a few sea cucumbers on the sea floor, each starting at a random place inside the roam radius, a
## random heading and a random ripple phase. The cucumbers creep by themselves (SeaCucumberCreeper); this node only
## keeps them inside the roam radius. Not a School. Freed with its parent tile. Unreplicated: every peer builds the same
## cucumbers from the same seed.

const CREEPER: PackedScene = preload("res://src/creature/sea_cucumber_creeper.tscn")
## Starting distance from the origin as a fraction of the roam radius, at most.
const START_FRACTION: float = 0.8
## Ripple and creep intensity (0 to 1) every cucumber runs at.
const INTENSITY: float = 0.6

var cucumbers: Array[SeaCucumberCreeper] = []
## Hull push-out (#1952). No sub in the scene: no effect.
var avoidance: CrawlerAvoidance = CrawlerAvoidance.new(false)
var roam_radius: float = 20.0
var _phases: PackedFloat32Array = PackedFloat32Array()


## Builds the cucumbers for [param def], seeded by [param seed_value]. Call once, before adding to the tree.
func setup(def: SpawnerDef, seed_value: int) -> void:
	for c: SeaCucumberCreeper in cucumbers:
		c.free()
	cucumbers.clear()
	_phases.clear()
	roam_radius = maxf(def.roam_radius, 1.0)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	for i: int in range(maxi(def.creature_count, 0)):
		var angle: float = rng.randf_range(0.0, TAU)
		var dist: float = roam_radius * START_FRACTION * sqrt(rng.randf())
		var yaw: float = rng.randf_range(0.0, TAU)
		_phases.append(rng.randf_range(0.0, TAU))
		var c: SeaCucumberCreeper = CREEPER.instantiate() as SeaCucumberCreeper
		c.name = "SeaCucumber_%d" % i
		cucumbers.append(c)
		add_child(c)
		c.position = Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
		c.rotation.y = yaw
		c.set_intensity(INTENSITY)


func _ready() -> void:
	# Set after the creepers' own _ready, which picks a random phase.
	for i: int in range(cucumbers.size()):
		cucumbers[i].set_phase(_phases[i])


## How many creatures this spawner owns.
func creature_count() -> int:
	return cucumbers.size()


## Pulls any cucumber that crept past the roam radius back onto it.
func step(_delta: float) -> void:
	for c: SeaCucumberCreeper in cucumbers:
		var flat: Vector3 = Vector3(c.position.x, 0.0, c.position.z)
		if flat.length() > roam_radius:
			var p: Vector3 = flat.normalized() * roam_radius
			c.position = Vector3(p.x, c.position.y, p.z)
		if is_inside_tree():
			c.position = to_local(avoidance.push_out(get_tree(), to_global(c.position)))


func _process(delta: float) -> void:
	step(delta)
