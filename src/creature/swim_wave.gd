@tool
class_name SwimWave
extends RefCounted
## Pure swim maths. A body chain is the spine bones then the tail: index 0 is the nose.
## All angles are yaw in radians, applied about the bone's up axis.


static func chain_size(t: SwimTuning) -> int:
	return t.spine_bones.size() + 1


## Body frequency (Hz) for a speed in 0..1.
static func frequency(t: SwimTuning, speed: float) -> float:
	return lerpf(t.idle_frequency, t.swim_frequency, clampf(speed, 0.0, 1.0))


## Phase (radians) of body bone `index` when the head phase is `phase`. Increases toward the tail by lag.
static func bone_phase(t: SwimTuning, phase: float, index: int) -> float:
	var lag: float = float(index) * t.lag_per_bone
	if index >= chain_size(t) - 1:
		lag += t.tail_extra_lag
	return phase - TAU * lag


## Amplitude (radians) of body bone `index` at `speed`.
static func amplitude(t: SwimTuning, index: int, speed: float) -> float:
	var n: int = chain_size(t)
	var pos: float = float(index) / float(maxi(n - 1, 1))
	var a: float = deg_to_rad(t.max_yaw_deg) * t.amplitude_curve.sample(pos)
	if index >= n - 1:
		a *= t.tail_extra_amplitude
	return a * lerpf(t.idle_amplitude, 1.0, clampf(speed, 0.0, 1.0))


## Total yaw of body bone `index`: the travelling wave plus the turn bend.
static func body_yaw(t: SwimTuning, index: int, phase: float, speed: float, turn: float) -> float:
	var n: int = chain_size(t)
	var pos: float = float(index) / float(maxi(n - 1, 1))
	var wave: float = amplitude(t, index, speed) * sin(bone_phase(t, phase, index))
	var bend: float = deg_to_rad(t.turn_bend_deg) * clampf(turn, -1.0, 1.0) * t.amplitude_curve.sample(pos)
	return wave + bend


## Pectoral flap yaw (left fin; negate for the right). Harder with a big turn or near speed 0.
## `drive` >= 0 overrides that automatic gain with a plain multiplier of `pectoral_deg` (0 holds the fins).
static func pectoral_yaw(t: SwimTuning, flap_phase: float, speed: float, turn: float, drive: float = -1.0) -> float:
	if drive >= 0.0:
		return deg_to_rad(t.pectoral_deg) * drive * sin(flap_phase)
	var gain: float = 1.0 + t.pectoral_turn_gain * absf(clampf(turn, -1.0, 1.0)) \
		+ t.pectoral_idle_gain * (1.0 - clampf(speed, 0.0, 1.0))
	return deg_to_rad(t.pectoral_deg) * gain * sin(flap_phase)


## Slight flutter plus a base sway for a still fin (dorsal, pelvic), `base_deg` at most.
static func still_fin_yaw(t: SwimTuning, flutter_phase: float, base_deg: float, body_phase: float) -> float:
	return deg_to_rad(base_deg) * sin(body_phase) + deg_to_rad(t.flutter_deg) * sin(flutter_phase)
