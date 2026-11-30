class_name AnemoneSwayModel
extends RefCounted
## The sea anemone's motion maths, with no scene and no skeleton: every function is pure, so tests call it directly.
## Angles are radians. `clock` is the sway phase (radians), `w` the withdraw amount 0..1, `strength` the current 0..1.


static func _pick(a: PackedFloat32Array, i: int) -> float:
	return a[clampi(i, 0, a.size() - 1)]


## Centre angle (radians) of sector `k` of ring index `ring` (0-based), going once round the crown.
static func sector_angle(t: AnemoneSwayTuning, ring: int, k: int) -> float:
	return TAU * (float(k) + 0.5) / float(t.sector_counts[ring])


## Sway phase of a sector: the wave runs round the crown (wave_turns) and lags outward ring by ring (ring_lag).
static func wave_phase(t: AnemoneSwayTuning, ring: int, k: int, clock: float) -> float:
	return clock - t.wave_turns * sector_angle(t, ring, k) - TAU * t.ring_lag * float(ring)


## Sway of a sector as (radial tilt, tangential tilt). Positive radial leans the tip outward.
## The current enlarges it; a withdrawn crown does not sway.
static func sway(t: AnemoneSwayTuning, ring: int, k: int, clock: float, strength: float, w: float) -> Vector2:
	var amp: float = deg_to_rad(_pick(t.sway_deg, ring)) * (1.0 + t.current_sway_gain * clampf(strength, 0.0, 1.0)) * (1.0 - clampf(w, 0.0, 1.0))
	var ph: float = wave_phase(t, ring, k, clock)
	return Vector2(amp * sin(ph), amp * t.tangent_ratio * cos(ph))


## Downstream lean of column bone `index`.
static func column_lean(t: AnemoneSwayTuning, index: int, strength: float) -> float:
	return deg_to_rad(_pick(t.column_lean_deg, index)) * clampf(strength, 0.0, 1.0)


## Extra downstream lean of a sector bone in ring `ring`.
static func crown_lean(t: AnemoneSwayTuning, ring: int, strength: float) -> float:
	return deg_to_rad(_pick(t.crown_lean_deg, ring)) * clampf(strength, 0.0, 1.0)


## Inward tilt of a sector bone in ring `ring`.
static func withdraw_tilt(t: AnemoneSwayTuning, ring: int, w: float) -> float:
	return deg_to_rad(_pick(t.withdraw_tilt_deg, ring)) * clampf(w, 0.0, 1.0)


## Scale of a column bone along its own axis.
static func column_scale(t: AnemoneSwayTuning, w: float) -> float:
	return 1.0 - t.column_shorten * clampf(w, 0.0, 1.0)


static func _smooth(x: float) -> float:
	var c: float = clampf(x, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)


## Withdraw amount `since` seconds after the trigger: in, hold, then relax. A negative `since` means no withdraw.
static func withdraw_amount(t: AnemoneSwayTuning, since: float) -> float:
	if since < 0.0:
		return 0.0
	if since < t.withdraw_in_s:
		return _smooth(since / maxf(t.withdraw_in_s, 0.0001))
	var rest: float = since - t.withdraw_in_s - t.withdraw_hold_s
	if rest <= 0.0:
		return 1.0
	return 1.0 - _smooth(rest / maxf(t.withdraw_out_s, 0.0001))


## Seconds from the trigger until the crown is back at rest.
static func withdraw_duration(t: AnemoneSwayTuning) -> float:
	return t.withdraw_in_s + t.withdraw_hold_s + t.withdraw_out_s
