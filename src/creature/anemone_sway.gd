class_name AnemoneSway
extends RefCounted
## Binds the sea anemone's bones by name and writes a pose from the motion model. No state of its own beyond the lookup.
## Every motion is a rotation about a skeleton-space axis, turned into each bone's own frame, so it does not depend on how
## the bones are oriented.

var tuning: AnemoneSwayTuning = null
var skel: Skeleton3D = null
var _col: Array[int] = []
var _sectors: Array[Array] = []         ## per ring (0-based), bone indices
var _rest_q: Dictionary = {}            ## bone index -> Quaternion
var _rest_g: Dictionary = {}            ## bone index -> Basis, global rest
var _radial: Dictionary = {}            ## sector bone index -> Vector3, horizontal outward direction (skeleton space)
var _up: Vector3 = Vector3.UP           ## skeleton space
var _col_axis: Dictionary = {}          ## column bone index -> Vector3, |bone-local up|, for scaling along the column


## Find every bone by name. A missing bone is an error (push_error) and returns false.
func setup(p_skel: Skeleton3D, p_tuning: AnemoneSwayTuning, to_skel: Basis) -> bool:
	skel = p_skel
	tuning = p_tuning
	_col.clear()
	_sectors.clear()
	_rest_q.clear()
	_rest_g.clear()
	_radial.clear()
	_col_axis.clear()
	var missing: PackedStringArray = PackedStringArray()
	for n: StringName in tuning.column_bones:
		var b: int = skel.find_bone(String(n))
		if b < 0:
			missing.append(String(n))
		_col.append(b)
	for r: int in tuning.sector_counts.size():
		var ring: Array[int] = []
		for k: int in tuning.sector_counts[r]:
			var name: String = tuning.sector_format % [r + 1, k]
			var b: int = skel.find_bone(name)
			if b < 0:
				missing.append(name)
			ring.append(b)
		_sectors.append(ring)
	if not missing.is_empty():
		push_error("AnemoneSway: skeleton has no bone named %s" % ", ".join(missing))
		return false
	_up = (to_skel * Vector3.UP).normalized()
	var axis_origin: Vector3 = skel.get_bone_global_rest(_col[0]).origin
	for b: int in skel.get_bone_count():
		_rest_q[b] = skel.get_bone_rest(b).basis.get_rotation_quaternion()
		_rest_g[b] = skel.get_bone_global_rest(b).basis
	for b: int in _col:
		_col_axis[b] = ((_rest_g[b] as Basis).inverse() * _up).abs().normalized()
	for ring: Array[int] in _sectors:
		for b: int in ring:
			var d: Vector3 = skel.get_bone_global_rest(b).origin - axis_origin
			d -= _up * d.dot(_up)
			_radial[b] = d.normalized()
	return true


func _write(b: int, q_skel: Quaternion) -> void:
	var g: Basis = _rest_g[b]
	var local: Basis = g.inverse() * Basis(q_skel) * g
	skel.set_bone_pose_rotation(b, (_rest_q[b] as Quaternion) * local.get_rotation_quaternion())


## Write the pose. `downstream` is the current's horizontal direction in skeleton space (any length, may be zero).
func pose(clock: float, downstream: Vector3, strength: float, w: float) -> void:
	var t: AnemoneSwayTuning = tuning
	var dir: Vector3 = downstream - _up * downstream.dot(_up)
	var lean_axis: Vector3 = Vector3.ZERO
	if dir.length_squared() > 0.000001:
		lean_axis = _up.cross(dir.normalized())
	var s: float = strength if lean_axis != Vector3.ZERO else 0.0
	for i: int in _col.size():
		var q: Quaternion = Quaternion.IDENTITY
		if lean_axis != Vector3.ZERO:
			q = Quaternion(lean_axis, AnemoneSwayModel.column_lean(t, i, s))
		_write(_col[i], q)
		var sc: float = AnemoneSwayModel.column_scale(t, w)
		skel.set_bone_pose_scale(_col[i], Vector3.ONE - (_col_axis[_col[i]] as Vector3) * (1.0 - sc))
	for r: int in _sectors.size():
		var ring: Array[int] = _sectors[r]
		for k: int in ring.size():
			var b: int = ring[k]
			var out: Vector3 = _radial[b]
			var tilt_axis: Vector3 = _up.cross(out)       # a positive turn about it leans the tip outward
			var sw: Vector2 = AnemoneSwayModel.sway(t, r, k, clock, s, w)
			var q: Quaternion = Quaternion(tilt_axis, sw.x - AnemoneSwayModel.withdraw_tilt(t, r, w)) * Quaternion(out, sw.y)
			if lean_axis != Vector3.ZERO:
				q = Quaternion(lean_axis, AnemoneSwayModel.crown_lean(t, r, s)) * q
			_write(b, q)
