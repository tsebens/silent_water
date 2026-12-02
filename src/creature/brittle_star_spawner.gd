class_name BrittleStarSpawner
extends Node3D
## A spawner that owns a few brittle stars on the sea floor, each starting at a random place inside the roam radius, a
## random heading and a random step phase. The stars crawl by themselves (SeaStarCrawler); this node only keeps them
## inside the roam radius. Not a School. Freed with its parent tile. Unreplicated: every peer builds the same stars
## from the same seed.

const CRAWLER: PackedScene = preload("res://src/creature/brittle_star_crawler.tscn")
## Starting distance from the origin as a fraction of the roam radius, at most.
const START_FRACTION: float = 0.8
## Crawl intensity (0 to 1) every star runs at.
const CRAWL: float = 0.5

var stars: Array[SeaStarCrawler] = []
## Hull push-out (#1952). No sub in the scene: no effect.
var avoidance: CrawlerAvoidance = CrawlerAvoidance.new(false)
var roam_radius: float = 20.0
var _phases: PackedFloat32Array = PackedFloat32Array()


## Builds the stars for [param def], seeded by [param seed_value]. Call once, before adding to the tree.
func setup(def: SpawnerDef, seed_value: int) -> void:
	for s: SeaStarCrawler in stars:
		s.free()
	stars.clear()
	_phases.clear()
	roam_radius = maxf(def.roam_radius, 1.0)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	for i: int in range(maxi(def.creature_count, 0)):
		var angle: float = rng.randf_range(0.0, TAU)
		var dist: float = roam_radius * START_FRACTION * sqrt(rng.randf())
		var yaw: float = rng.randf_range(0.0, TAU)
		_phases.append(rng.randf_range(0.0, TAU))
		var s: SeaStarCrawler = CRAWLER.instantiate() as SeaStarCrawler
		s.name = "BrittleStar_%d" % i
		stars.append(s)
		add_child(s)
		s.position = Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
		s.rotation.y = yaw
		s.set_crawl(CRAWL)


func _ready() -> void:
	# Set after the crawlers' own _ready, which sizes their clocks.
	for i: int in range(stars.size()):
		stars[i].set_step_phase(_phases[i])


## How many creatures this spawner owns.
func creature_count() -> int:
	return stars.size()


## Pulls any star that crawled past the roam radius back onto it.
func step(_delta: float) -> void:
	for s: SeaStarCrawler in stars:
		var flat: Vector3 = Vector3(s.position.x, 0.0, s.position.z)
		if flat.length() > roam_radius:
			var p: Vector3 = flat.normalized() * roam_radius
			s.position = Vector3(p.x, s.position.y, p.z)
		if is_inside_tree():
			s.position = to_local(avoidance.push_out(get_tree(), to_global(s.position)))


func _process(delta: float) -> void:
	step(delta)
