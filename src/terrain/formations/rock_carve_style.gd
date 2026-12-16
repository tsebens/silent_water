class_name RockCarveStyle
extends Resource
## How a rock formation is carved (M36.2, #2410): the prototype's `BASE` and `STYLES` in `tools/cliff_spike/cliff4.py`
## (#2302), one Resource per style. [method preset] gives the two ported so far, `bedded` and `blend` (the four
## weathering kinds mixed by noise fields). Lengths in metres, angles in degrees; a Vector2 is a uniform range.

@export var style_name: StringName = &"bedded"

@export_group("Shape")
## How far the face leans back from upright.
@export var batter_deg: float = 5.0
## Spacing of the master columns the big blocks break out between.
@export var master: Vector2 = Vector2(8.0, 22.0)
## At an open end the top tapers down to the slope over this length.
@export var taper: float = 28.0
## Big breakouts (setbacks and ledges) from above.
@export var cuts: int = 16
@export var ledge: Vector2 = Vector2(1.0, 4.0)
@export var setback: Vector2 = Vector2(6.0, 14.0)
@export var buttress: Vector2 = Vector2(2.0, 5.0)
## How far the top stands above the band's top.
@export var cap: float = 1.5
## The deepest a block runs back into the hill, except that a block runs on until the hill behind comes up to its top
## (no more than [constant RockCarve.HILL_REACH_M] back, #2462).
@export var deep: float = 45.0
## How steeply, in degrees below level, a block's top and bottom fall going back from its face: what runs back sinks
## into the ground behind before it runs far (#2462).
@export_range(0.0, 30.0, 0.5) var run_slope_deg: float = 10.0
## Spike (#2484): fit the face to the land by mapping rather than by trimming each block. Every block runs back to one
## depth per sample along the guide, and the mapping to the world drapes everything behind the brow down at the run
## slope until it passes under the ground ([method RockCarve.drape]).
@export var drape: bool = false
## A debug view of the drape (spike #2484): the formation is drawn as its pieces' draped boxes ([RockBoxes]) in place
## of the carved blocks, with no fallen rock. Needs [member drape].
@export var boxes: bool = false
## How much further than 8 m behind the wall's top the ground is looked for, to hold the wall up (the rock fades where
## it is not there): negative for the wall's own height (no more than [member deep]), which suits the generator's steep
## slopes; the prototype used 0, for near-upright faces.
@export var look_back: float = -1.0
## Scale of the smooth bend of every cut line.
@export var bend: float = 1.0

@export_group("Beds and joints")
@export var bed: Vector2 = Vector2(2.0, 7.0)
@export var thin: Vector2 = Vector2(0.7, 1.4)
@export var thin_share: float = 0.3
@export var weak: Vector2 = Vector2(0.5, 1.4)
@export var weak_share: float = 0.0
@export var joint: Vector2 = Vector2(6.0, 16.0)
## How far a cut sets the cells on its two sides apart, at most.
@export var inset: float = 0.3
@export var cracks: int = 5

@export_group("Weathering")
## Per-cell tilt of the face: across (u) and up (y), as a normal's spread.
@export var tilt: Vector2 = Vector2(0.04, 0.05)
## Chance of a chip off a corner, and its size.
@export var chip: float = 0.25
@export var chip_size: Vector2 = Vector2(0.3, 1.2)
@export var bevel: Vector2 = Vector2(0.1, 0.22)
## Runnels (0 or 1) and rounding (0 or 1), each scaled by its field where mixed.
@export var flutes: float = 0.0
@export var round: float = 0.0
## The four weathering kinds (beds, massive chips, eroded rounding, flutes) vary by noise fields over the face.
@export var mix: bool = false


## A copy of one of the ported styles: `bedded` or `blend`. Anything else gives `bedded`.
static func preset(which: StringName) -> RockCarveStyle:
	var s: RockCarveStyle = RockCarveStyle.new()
	s.style_name = which
	match which:
		&"blend":
			s.weak_share = 0.45
			s.thin_share = 0.3
			s.joint = Vector2(9.0, 28.0)
			s.chip = 0.9
			s.chip_size = Vector2(0.6, 2.6)
			s.flutes = 1.0
			s.round = 1.0
			s.cracks = 7
			s.tilt = Vector2(0.06, 0.08)
			s.mix = true
		_:
			s.style_name = &"bedded"
			s.weak_share = 0.45
			s.thin_share = 0.45
			s.bed = Vector2(2.0, 5.0)
			s.joint = Vector2(9.0, 24.0)
	return s
