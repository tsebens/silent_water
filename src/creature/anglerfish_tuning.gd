class_name AnglerfishTuning
extends Resource
## Every number that shapes how the anglerfish moves. Tune here, not in code.

@export_group("Bones")
## Spine bones, head end to tail; the tail bone follows them in the body chain.
@export var spine_bones: PackedStringArray = PackedStringArray(["spine0", "spine1", "spine2", "spine3"])
@export var tail_bone: StringName = &"tail"
@export var head_bone: StringName = &"head"
@export var jaw_bone: StringName = &"jaw"
## Lure stalk chain, root to bulb.
@export var lure_bones: PackedStringArray = PackedStringArray(["lure0", "lure1", "lure2"])
@export var pectoral_bones: PackedStringArray = PackedStringArray(["pectoral_l", "pectoral_r"])
## Dorsal and ventral fins, in that order.
@export var fin_bones: PackedStringArray = PackedStringArray(["dorsal", "ventral"])

@export_group("Wave")
## Body wave frequency (Hz) at speed 0 and at speed 1. Slower than the herring's.
@export var idle_frequency: float = 0.12
@export var swim_frequency: float = 0.55
## Phase lag per body bone, as a fraction of a cycle.
@export var lag_per_bone: float = 0.14
## Peak yaw (degrees) at speed 1 for each body bone (spine bones, then tail). Smaller than the herring's.
@export var body_yaw_deg: PackedFloat32Array = PackedFloat32Array([4.0, 8.0, 12.0, 16.0, 20.0])
## Share of full amplitude left at speed 0.
@export_range(0.0, 1.0) var idle_amplitude: float = 0.05
## Heavy head: its yaw is a small share of the wave, in degrees.
@export var head_yaw_deg: float = 1.0

@export_group("Lure")
@export var lure_frequency: float = 0.17
## Yaw swing (degrees) of each stalk bone; the bob is a pitch about the bone's side axis.
@export var lure_swing_deg: PackedFloat32Array = PackedFloat32Array([4.0, 8.0, 12.0])
@export var lure_bob_deg: PackedFloat32Array = PackedFloat32Array([3.0, 6.0, 9.0])
## Cycle fraction each stalk bone lags the one before it; the whole stalk lags the body by `lure_body_lag`.
@export var lure_lag_per_bone: float = 0.12
@export var lure_body_lag: float = 0.2
## The bob runs at this multiple of the swing frequency.
@export var lure_bob_ratio: float = 0.7

@export_group("Jaw")
## Resting breathing gape: between `gape_min_deg` and `gape_max_deg`, one cycle every 1 / `gape_frequency` seconds.
@export var gape_frequency: float = 0.25
@export var gape_min_deg: float = 2.0
@export var gape_max_deg: float = 7.0
## Jaw angle (degrees) at the top of a snap, and how long it opens and shuts (seconds).
@export var snap_open_deg: float = 38.0
@export var snap_open_time: float = 0.35
@export var snap_close_time: float = 0.08
## Sign of the pitch that opens the jaw about its local X axis.
@export var jaw_open_sign: float = 1.0

@export_group("Fins")
@export var pectoral_frequency: float = 0.35
@export var pectoral_deg: float = 8.0
## Extra pectoral amplitude (multiple of the base) at speed 0, where the fish sculls to hang.
@export var pectoral_idle_gain: float = 1.5
@export var flutter_frequency: float = 1.1
@export var flutter_deg: float = 2.0
