class_name SubObstacle
extends RefCounted
## Read-only view of the sub for avoidance: its pose, velocity and a padded hull volume.
## The hull is a capsule along the sub's local Z. Nothing here writes to the sub.

## Half the capsule's axis length (m) and its radius (m), in sub-local space.
var hull_half_length: float = 9.0
var hull_radius: float = 3.5
## Counts hull tests, so tests can assert the early out.
var hull_tests: int = 0

var _frame: SubFrame


## The obstacle for the node in group `sub_frame`, or null in a scene without a sub.
static func find(tree: SceneTree) -> SubObstacle:
	if tree == null:
		return null
	var frame: SubFrame = tree.get_first_node_in_group(&"sub_frame") as SubFrame
	if frame == null:
		return null
	var o: SubObstacle = SubObstacle.new()
	o._frame = frame
	return o


func sub_transform() -> Transform3D:
	return _frame.sub_transform if _frame != null else Transform3D.IDENTITY


## The node the sub frame moves, whose space the sub's pose is expressed in. Null without one.
func world_root() -> Node3D:
	return _frame.world_root if _frame != null else null


func sub_velocity() -> Vector3:
	return _frame.sub_velocity if _frame != null else Vector3.ZERO


## Radius (m) of a sphere around the sub's origin that holds the hull.
func bounding_radius() -> float:
	return hull_half_length + hull_radius


## Nearest point on the hull's axis to a world point, for pose `xf`.
func axis_point(xf: Transform3D, world_point: Vector3) -> Vector3:
	var local: Vector3 = xf.affine_inverse() * world_point
	local = Vector3(0.0, 0.0, clampf(local.z, -hull_half_length, hull_half_length))
	return xf * local


## True if `world_point` lies inside the hull grown by `padding`.
func contains(xf: Transform3D, world_point: Vector3, padding: float = 0.0) -> bool:
	hull_tests += 1
	return world_point.distance_to(axis_point(xf, world_point)) < hull_radius + padding


## Moves a point inside the padded hull to the nearest point outside it. Others are returned unchanged.
func push_out(xf: Transform3D, world_point: Vector3, padding: float = 0.0) -> Vector3:
	hull_tests += 1
	var axis: Vector3 = axis_point(xf, world_point)
	var r: float = hull_radius + padding
	var d: Vector3 = world_point - axis
	if d.length() >= r:
		return world_point
	if d.length_squared() < 1e-8:
		d = xf.basis.y  # exactly on the axis: any outward direction will do
	return axis + d.normalized() * (r + 0.001)
