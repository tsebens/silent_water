class_name SiteCables
extends Node3D
## Lays a site's own cables. A cable is a pair of cable glands (`assets/models/facility_parts/cable_gland`): the
## site's model places the glands and builds no cable. The pair is named one of two ways:
## - two glands that are direct children of the site scene, named `Gland_<cable>_a` and `Gland_<cable>_b`;
## - a `Cable_<cable>` child of the site whose `from` and `to` metadata are the paths of its two glands from the
##   site's root. This reaches a gland inside an instanced part (the access cube carries one on each side, for
##   whichever site stands beside it).
## A `Cable_<cable>` whose `to` names a node that is not a gland (a Marker3D, by convention `Lead_<cable>`) is a
## lead off the site, to the network: it runs from its gland to that point and goes into the seabed there.
## A `Deck_<name>` child with a `size` metadata (Vector2: its x and z extents) is a flat top the cables rest on,
## centred on the node at its height: a plinth, so a cable crosses it on top and drops off its edge.
## Each cable leaves its two glands along their axes and is joined between them
## ([CablePath]), then settles on the ground as the network's lines do ([CableRun]), draping over a cable laid
## before it ([CableBed]). Heaviest gauge first, then by name. A gland with no partner gets no cable.
##
## The node is a child of the site and works in the site's frame; the site stands upright (it may be turned).

const PREFIX: String = "Gland_"
const LINK_PREFIX: String = "Cable_"
const DECK_PREFIX: String = "Deck_"
const NODE_NAME: String = "SiteCables"
## Sample spacing of a cable's planned path, metres.
const STEP_M: float = 0.5

@export var tuning: CableTuning = preload("res://src/network/presets/cable_tuning.tres")
## Straight run (m) out of a gland before the cable may turn.
@export var exit_m: float = 0.4
## Length (m) over which a lead off the site goes into the seabed at its far end.
@export var bury_m: float = 3.0
## How deep the end of such a lead is buried, in cable radii (its centre below where it would lie).
@export var bury_radii: float = 3.0

var _site: Node3D = null
var _ground: TerrainSite = null
var _runs: Dictionary = {}  # cable name -> CableRun
var _order: Array[String] = []
var _bed: CableBed = CableBed.new()
var _tails: Dictionary = {}  # cable name -> Vector2, the buried end of a lead off the site
var _decks: Array[Array] = []  # [inverse Transform3D of the deck node, half extents Vector2, top height]


## Lay the cables of [param site] under a new [SiteCables] child of it, on [param ground] (null: the flat ground the
## site's model stands on, y = 0 in its frame). Null when the site has no gland pair.
static func lay_for(site: Node3D, ground: TerrainSite = null) -> SiteCables:
	if pairs(site).is_empty():
		return null
	var c: SiteCables = SiteCables.new()
	c.name = NODE_NAME
	site.add_child(c)
	c.lay(site, ground)
	return c


## The cables of [param site]: cable name -> [gland a, gland b], for every complete pair among its children and
## every `Cable_<cable>` child whose two glands exist.
static func pairs(site: Node) -> Dictionary:
	var ends: Dictionary = {}
	for child: Node in site.get_children():
		var node_name: String = String(child.name)
		if node_name.begins_with(LINK_PREFIX) and child.has_meta(&"from") and child.has_meta(&"to"):
			var from: Node3D = site.get_node_or_null(NodePath(String(child.get_meta(&"from")))) as Node3D
			var to: Node3D = site.get_node_or_null(NodePath(String(child.get_meta(&"to")))) as Node3D
			ends[node_name.substr(LINK_PREFIX.length())] = [from, to]
			continue
		if not (child is Node3D) or not node_name.begins_with(PREFIX):
			continue
		var slot: int = 0 if node_name.ends_with("_a") else (1 if node_name.ends_with("_b") else -1)
		if slot < 0:
			continue
		var cable: String = node_name.substr(PREFIX.length(), node_name.length() - PREFIX.length() - 2)
		var held: Array = ends.get(cable, [null, null]) as Array
		held[slot] = child
		ends[cable] = held
	var out: Dictionary = {}
	for cable: String in ends:
		var held: Array = ends[cable] as Array
		if held[0] != null and held[1] != null:
			out[cable] = held
	return out


## [param gland] as a cable end in [param site]'s frame: the end of its plug (its `Cable` marker; the gland's own
## origin without one) and its +Z axis in plan.
static func end_of(site: Node3D, gland: Node3D) -> CablePath.End:
	var xf: Transform3D = _in_site(site, gland)
	var marker: Node3D = gland.get_node_or_null("Cable") as Node3D
	var tip: Vector3 = xf * (marker.position if marker != null else Vector3.ZERO)
	return CablePath.End.at(tip, Vector2(xf.basis.z.x, xf.basis.z.z))


static func is_gland(node: Node) -> bool:
	return node != null and node.scene_file_path.contains("cable_gland")


## [param node]'s transform in [param site]'s frame.
static func _in_site(site: Node3D, node: Node3D) -> Transform3D:
	var xf: Transform3D = Transform3D.IDENTITY
	var n: Node3D = node
	while n != null and n != site:
		xf = n.transform * xf
		n = n.get_parent() as Node3D
	return xf


## The gauge of the cable [param gland] holds: the size of its scene (`cable_gland_field`, `_trunk` or `_hub`).
static func gauge_of(gland: Node) -> int:
	var path: String = gland.scene_file_path
	for g: int in range(CableGauges.ORDER.size() - 1, 0, -1):
		if path.contains("_%s." % CableGauges.ORDER[g]):
			return g + 1
	return 1


func lay(site: Node3D, ground: TerrainSite = null) -> void:
	clear()
	_site = site
	_ground = ground
	if tuning == null:
		tuning = CableTuning.new()
	var found: Dictionary = pairs(site)
	for child: Node in site.get_children():
		if child is Node3D and String(child.name).begins_with(DECK_PREFIX) and child.has_meta(&"size"):
			var deck: Node3D = child as Node3D
			_decks.append([deck.transform.affine_inverse(), (deck.get_meta(&"size") as Vector2) * 0.5, deck.position.y])
	var gauges: Dictionary = {}
	for cable: String in found:
		var held: Array = found[cable] as Array
		var free: bool = not is_gland(held[1] as Node)
		gauges[cable] = gauge_of(held[0] as Node) if free else mini(gauge_of(held[0] as Node), gauge_of(held[1] as Node))
		_order.append(cable)
	_order.sort_custom(func(a: String, b: String) -> bool:
		return gauges[a] > gauges[b] if gauges[a] != gauges[b] else a < b)
	var material: Material = WorldRoleMaterial.lookup(tuning.role)
	var plan: NetworkTuning = NetworkTuning.new()
	plan.gland_exit_m = exit_m
	for i: int in _order.size():
		var cable: String = _order[i]
		var held: Array = found[cable] as Array
		var a: CablePath.End = end_of(site, held[0] as Node3D)
		var gauge: int = gauges[cable]
		var bend: float = CableGauges.bend_radius_for(gauge)
		plan.min_bend_radius_m = bend
		var path: PackedVector3Array = PackedVector3Array()
		var end_y: float = NAN
		if is_gland(held[1] as Node):
			var b: CablePath.End = end_of(site, held[1] as Node3D)
			path = CablePath.between(a, b, plan, bend, STEP_M)
			end_y = b.tip.y
		else:
			var tail: Vector3 = _in_site(site, held[1] as Node3D).origin
			_tails[cable] = Vector2(tail.x, tail.z)
			path = CablePath.to_point(a, Vector2(tail.x, tail.z), plan, bend, STEP_M)
		var run: CableRun = CableRun.create(i, path, gauge, tuning, material, "Cable_%s" % cable)
		run.clamp_start = a.tip.y
		run.clamp_end = end_y
		run.group.set_meta(&"cable", cable)
		add_child(run.group)
		_runs[cable] = run
		_seat(run)
		_bed.add(run)
	WorldRoleMaterial.mark_world(self)
	if _ground != null and not _ground.detail_tile_applied.is_connected(_on_tile):
		_ground.detail_tile_applied.connect(_on_tile)


func clear() -> void:
	if _ground != null and is_instance_valid(_ground) and _ground.detail_tile_applied.is_connected(_on_tile):
		_ground.detail_tile_applied.disconnect(_on_tile)
	for c: Node in get_children():
		remove_child(c)
		c.free()
	_runs.clear()
	_order.clear()
	_bed.clear()
	_tails.clear()
	_decks.clear()


## Names of the cables laid, in the order they were laid.
func cable_names() -> Array[String]:
	return _order.duplicate()


## Seated centre points of a cable, in the site's frame (empty when there is none).
func cable_points(cable: String) -> PackedVector3Array:
	var run: CableRun = _runs.get(cable) as CableRun
	return run.points if run != null else PackedVector3Array()


func cable_radius(cable: String) -> float:
	var run: CableRun = _runs.get(cable) as CableRun
	return run.radius if run != null else 0.0


func _seat(run: CableRun) -> void:
	var cable: String = String(run.group.get_meta(&"cable", ""))
	run.seat(func(xz: Vector2) -> float:
		var on: float = maxf(maxf(_ground_support(run.radius, xz), _deck_support(run.radius, xz)), _bed.support(run, xz))
		return on - _burial(cable, run.radius, xz), tuning)


## The lowest a cable of [param radius] can sit on a deck at [param xz] (site frame); far below where there is none.
func _deck_support(radius: float, xz: Vector2) -> float:
	var best: float = -INF
	for deck: Array in _decks:
		var p: Vector3 = (deck[0] as Transform3D) * Vector3(xz.x, 0.0, xz.y)
		var half: Vector2 = deck[1] as Vector2
		if absf(p.x) <= half.x and absf(p.z) <= half.y:
			best = maxf(best, float(deck[2]) + radius)
	return best


## How far below its support a lead off the site lies at [param xz]: nothing until [member bury_m] from its far
## end, then eased down to [member bury_radii] radii at the end.
func _burial(cable: String, radius: float, xz: Vector2) -> float:
	if not _tails.has(cable) or bury_m <= 0.0:
		return 0.0
	var t: float = 1.0 - clampf(xz.distance_to(_tails[cable] as Vector2) / bury_m, 0.0, 1.0)
	return bury_radii * radius * smoothstep(0.0, 1.0, t)


## The lowest a cable of [param radius] can sit on the ground at [param xz] (site frame).
func _ground_support(radius: float, xz: Vector2) -> float:
	# A terrain that has not generated yet has no heights: the cable lies flat until its tiles arrive and reseat it.
	if _ground == null or _ground.output == null:
		return tuning.centre_lift(radius, 1.0, 0.0)
	var frame: Transform3D = _site.global_transform if _site.is_inside_tree() else _site.transform
	var w: Vector3 = frame * Vector3(xz.x, 0.0, xz.y)
	var s: Vector2 = _ground.surface_at(w.x, w.z)
	return _ground.mesh_height_at(w.x, w.z) - frame.origin.y + tuning.centre_lift(radius, s.x, s.y)


## The ground changed: every cable is laid again, in order (a site's cables are few and short).
func _on_tile(_area: Rect2) -> void:
	for cable: String in _order:
		_seat(_runs[cable] as CableRun)
