@tool
class_name SeaweedSwayTuning
extends Resource
## Every name and number that shapes how the seaweed sways. Tune here, not in code.

@export_group("Bones")
## Stipe bone names: this format filled with (stipe, bone). Both count from 0. The root bone is never driven.
@export var bone_format: String = "s%d_%d"
## Number of stipes in the clump.
@export var stipe_count: int = 6
## Bones per stipe chain, base first.
@export var bones_per_stipe: int = 4

@export_group("Sway")
## Base sway cycle (Hz) in still water.
@export var sway_frequency: float = 0.2
## Peak sway (degrees) per bone along the chain, base first. The base stays nearly planted; the tip moves most.
@export var sway_deg: PackedFloat32Array = PackedFloat32Array([1.0, 4.0, 8.0, 13.0])
## Cycle fraction each bone lags the one below it: the wave runs from base to tip.
@export var bone_lag: float = 0.12
## Each stipe's period differs by up to this fraction (0.1 = +/-10 %), spread evenly across the clump.
@export var period_spread: float = 0.12
## Phase step (radians) between neighbouring stipes at the start, so stipes of one clump are never in step.
@export var stipe_phase_step: float = 2.4

@export_group("Current")
## Lean downstream (degrees) per bone at full current strength.
@export var lean_deg: PackedFloat32Array = PackedFloat32Array([3.0, 8.0, 14.0, 20.0])
## Sway amplitude is this much larger at full strength (0.5 = half as much again).
@export var current_sway_gain: float = 0.5
## Sway frequency is this much higher at full strength (1.0 = twice as fast).
@export var current_frequency_gain: float = 1.0
## Direction the sway swings along when there is no current (skeleton space, horizontal part used).
@export var rest_direction: Vector3 = Vector3(1.0, 0.0, 0.0)

@export_group("Flutter")
## Extra high-frequency wobble (degrees) per bone. Only the frond-bearing tip bones flutter.
@export var flutter_deg: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 1.0, 3.0])
## Flutter frequency as a multiple of the stipe's own sway frequency.
@export var flutter_ratio: float = 3.7
## The flutter grows by this much at full current strength (choppier water).
@export var current_flutter_gain: float = 1.0
