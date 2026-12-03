class_name SurvivorClock
extends RefCounted
## One survivor's displayed clock, a pure model of their [BreathingNode]: the phase
## (passing out, then dying), the seconds left as a digital countdown, and two bar
## fractions (green: conscious time left, red: unconscious time left). With an
## infinite estimate there is no clock. Each bar's full length is the longest estimate
## seen for it, so the bar drains as the node counts down.

enum Phase { PASSOUT, DEATH }

## Palette swatches of the bars.
const CONSCIOUS_SWATCH: StringName = &"light_ok"
const UNCONSCIOUS_SWATCH: StringName = &"light_alarm"

var seconds_to_passout: float = INF
var seconds_to_death: float = INF
var _conscious_full: float = 0.0
var _unconscious_full: float = 0.0


## Feeds the node's current estimate (seconds to passing out, seconds to death).
func update(to_passout: float, to_death: float) -> void:
	seconds_to_passout = to_passout
	seconds_to_death = to_death
	if is_finite(to_passout):
		_conscious_full = maxf(_conscious_full, to_passout)
	if is_finite(to_death):
		_unconscious_full = maxf(_unconscious_full, to_death)


func update_from(node: BreathingNode) -> void:
	update(node.seconds_to_passout, node.seconds_to_death)


## False when the estimate is infinite: nothing to show.
func has_clock() -> bool:
	return is_finite(seconds_to_passout) and is_finite(seconds_to_death)


func phase() -> Phase:
	return Phase.PASSOUT if seconds_to_passout > 0.0 else Phase.DEATH


## Seconds the countdown shows: to passing out, then to death.
func seconds_left() -> float:
	if not has_clock():
		return INF
	return seconds_to_passout if phase() == Phase.PASSOUT else seconds_to_death


## "M:SS" (or "H:MM:SS" from an hour); empty with no clock.
func text() -> String:
	if not has_clock():
		return ""
	var total: int = ceili(seconds_left())
	var s: int = total % 60
	var m: int = (total / 60) % 60
	var h: int = total / 3600
	if h > 0:
		return "%d:%02d:%02d" % [h, m, s]
	return "%d:%02d" % [m, s]


## Green bar: conscious time left over the longest seen; empty once passed out.
func conscious_fraction() -> float:
	if not has_clock() or phase() == Phase.DEATH:
		return 0.0
	return _fraction(seconds_to_passout, _conscious_full)


## Red bar: unconscious time left over the longest seen; full while conscious.
func unconscious_fraction() -> float:
	if not has_clock():
		return 0.0
	return _fraction(seconds_to_death, _unconscious_full)


func conscious_color() -> Color:
	return Palette.main().color(CONSCIOUS_SWATCH)


func unconscious_color() -> Color:
	return Palette.main().color(UNCONSCIOUS_SWATCH)


static func _fraction(left: float, full: float) -> float:
	if full <= 0.0:
		return 0.0
	return clampf(left / full, 0.0, 1.0)
