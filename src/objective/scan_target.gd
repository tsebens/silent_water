class_name ScanTarget
extends Node3D
## A Raindrop sensor array: the thing the crew came to scan. Overbuilt,
## labelled, a dim red beacon, and an acoustic pinger the sonar operator can
## home in on. Lives under the world root (world space).

## Pinger level at 1 m. Audible on the hydrophone from a few hundred metres.
const PINGER_DB: float = 105.0

## The generated sensor array site (#1141).
const SITE_SCENE: String = "res://assets/models/facilities/sensor_array/sensor_array.tscn"

## The station-list entry the array anchors to.
@export var station_id: StringName = DiveTerrain.OBJECTIVE_STATION


func _ready() -> void:
	place_on_site()
	add_to_group(&"scan_target")
	add_to_group(&"outside_sources")
	_build()


## The array stands on the pad the terrain placed for its station.
func place_on_site() -> void:
	var site: TerrainSite = get_node_or_null("../Site") as TerrainSite
	if site != null and site.output != null:
		var placed: TerrainPlacement.Placed = site.placement(station_id)
		if placed != null:
			position = Vector3(placed.x, placed.y, placed.z)


func outside_db() -> float:
	return PINGER_DB


func outside_stream() -> AudioStream:
	return ProceduralSounds.pinger()


func _build() -> void:
	var pal: Palette = Palette.main()
	var scene: Node3D = (load(SITE_SCENE) as PackedScene).instantiate() as Node3D
	scene.name = "Site"
	add_child(scene)
	# The site's own cables, gland to gland, on the ground it stands on.
	SiteCables.lay_for(scene, get_node_or_null("../Site") as TerrainSite)
	var anchor: Marker3D = scene.get_node_or_null("beacon") as Marker3D
	var beacon: OmniLight3D = OmniLight3D.new()
	beacon.name = "Beacon"
	beacon.light_color = pal.color(&"light_infra_red")
	beacon.light_energy = 2.0
	beacon.omni_range = 10.0
	add_child(beacon)
	beacon.position = scene.position + (anchor.position if anchor != null else Vector3(0, 10.2, 0))
	var tween: Tween = create_tween().set_loops()
	tween.tween_property(beacon, "light_energy", 0.1, 0.8)
	tween.tween_property(beacon, "light_energy", 2.0, 0.2)
