class_name TerrainLabDiveBuild
extends Node3D
## The Terrain Lab's full dive build (#2389), built the way the game builds a dive, from the lab's own configuration
## rather than [DiveTerrain]'s:
## - the ground: a [TerrainSite] on the game's terrain material, its 2 m detail tiles filled in on the worker pool
##   nearest the start first;
## - decoration: the site's own streaming decoration around a focus point, as around the sub in a dive;
## - the network: a [NetworkSite] with every cable, junction vault and power plant of the generator's record;
## - structures: the scan objective's sensor array on its pad, and a pad outline at every other placed site (station
##   sites have no buildings in a dive yet).
## The preview builds one ([TerrainLabPreviewScene]), and so does the map view when its full-build layer is on
## ([TerrainLabMapView]); nothing in the game refers to it. In the editor the site gets no frames of its own, so the
## owner calls [method step] each frame.

## Decoration is placed within this of the focus (m): the game's radius around the sub.
const DECORATION_RADIUS_M: float = 100.0
## The lab shows the whole map from afar with little fog, so nothing is culled by distance.
const NO_CULL_M: float = 1.0e7
## A pad outline floats this far over the ground (m), and its centre post is this tall (m).
const PAD_LIFT_M: float = 1.0
const PAD_POST_M: float = 40.0
const PAD_STEPS: int = 64
## Swatch of the pad outlines: the map view's placement colour.
const PAD_SWATCH: StringName = &"sub_orange"

var site: TerrainSite = null
var network: NetworkSite = null
## The scan objective's sensor array, or null when the map placed no objective site.
var sensor_array: Node3D = null
## The pad outlines of the placed sites other than the objective, or null when there are none.
var pads: MeshInstance3D = null


## Builds everything for [param out], generated from [param c]. With [param detail] false the ground stays the 10 m
## macro grid (tests about other things skip the detail pass's whole-map preparation).
func build(c: TerrainConfiguration, out: TerrainOutput, detail: bool = true) -> void:
	clear()
	site = TerrainSite.new()
	site.name = "Site"
	site.fog_distance = NO_CULL_M
	# Nothing in the lab collides, so only the tile under the focus gets a body.
	site.collision_range = 0.0
	site.decoration_radius = 0.0
	add_child(site)
	site.build(out)
	if detail:
		site.begin_detail(c.stations, c.preset, c.rules, c.seed_value)
	if out.network != null:
		network = NetworkSite.new()
		network.name = "NetworkSite"
		add_child(network)
		network.build(out.network, site)
	_build_structures(out)


func clear() -> void:
	# Wait out the site's worker jobs first: in the editor its own exit notifications do not run (not a tool script).
	if site != null:
		site.clear()
	for n: Node in [network, sensor_array, pads, site]:
		if n != null:
			remove_child(n)
			n.free()
	network = null
	sensor_array = null
	pads = null
	site = null


## Turns the decoration on (streamed in around the focus) or off (every prop freed).
func set_decorations(on: bool) -> void:
	if site != null:
		site.decoration_radius = DECORATION_RADIUS_M if on else 0.0


## Where the view is, as the game tells the site and network each frame with the sub: decoration follows it.
func focus(point: Vector3) -> void:
	if site == null or site.output == null:
		return
	site.update_focus(point, [point] as Array[Vector3])
	if network != null:
		network.update_focus(point)


## One frame of the detail fill, for an owner in the editor, where the site's own frame callback does not run.
func step() -> void:
	if site != null:
		site.step()


## " [detail 120/400]" while the detail tiles fill in, " [detail done]" once they are in, "" with no detail pass.
func detail_summary() -> String:
	if site == null:
		return ""
	var p: Vector2i = site.detail_progress()
	if p.y <= 0:
		return ""
	if p.x >= p.y:
		return " [detail done]"
	return " [detail %d/%d]" % [p.x, p.y]


## The sensor array on the objective's pad, and an outline round every other placed site's footprint.
func _build_structures(out: TerrainOutput) -> void:
	var objective: TerrainPlacement.Placed = out.placements.get(DiveTerrain.OBJECTIVE_STATION) as TerrainPlacement.Placed
	if objective != null:
		sensor_array = (load(ScanTarget.SITE_SCENE) as PackedScene).instantiate() as Node3D
		sensor_array.name = "SensorArray"
		sensor_array.position = Vector3(objective.x, objective.y, objective.z)
		add_child(sensor_array)
		WorldRoleMaterial.mark_world(sensor_array)
	var mesh: ImmediateMesh = ImmediateMesh.new()
	var drawn: int = 0
	for id: Variant in out.placements:
		var p: TerrainPlacement.Placed = out.placements[id] as TerrainPlacement.Placed
		if p == null or p == objective:
			continue
		mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		for k: int in PAD_STEPS + 1:
			var a: float = TAU * k / PAD_STEPS
			var x: float = p.x + cos(a) * p.footprint_m
			var z: float = p.z + sin(a) * p.footprint_m
			mesh.surface_add_vertex(Vector3(x, site.height_at(x, z) + PAD_LIFT_M, z))
		mesh.surface_end()
		mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		mesh.surface_add_vertex(Vector3(p.x, p.y, p.z))
		mesh.surface_add_vertex(Vector3(p.x, p.y + PAD_POST_M, p.z))
		mesh.surface_end()
		drawn += 1
	if drawn == 0:
		return
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Palette.main().color(PAD_SWATCH)
	pads = MeshInstance3D.new()
	pads.name = "Pads"
	pads.mesh = mesh
	pads.material_override = mat
	pads.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pads)
