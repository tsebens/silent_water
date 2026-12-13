class_name LoadingScreen
extends CanvasLayer
## The full-screen pre-dive loading screen (#1808). It names the stage now running and shows one bar: the first
## [constant GENERATION_SHARE] of it is the terrain generator's weighted progress ([TerrainJob.progress], #1803),
## the rest is the detail tiles around the start, up to [signal TerrainSite.start_ready] (#1805). The bar never
## moves backwards. It frees itself when the site it is attached to reports start_ready (or on [method finish]).

## The part of the bar the generator fills.
const GENERATION_SHARE: float = 0.7
## Share of the whole bar for the step between the two (placing the site, the network and the sub).
const PLACING_SHARE: float = 0.05
const LAYER: int = 100
const STAGE_NAMES: Dictionary = {
	&"landforms": "Shaping the land",
	&"early_gate": "Checking the map",
	&"erosion": "Eroding the seabed",
	&"shallow": "Shaping the shallows",
	&"features": "Carving features",
	&"landform_classes": "Classifying the ground",
	&"biomes": "Laying out biomes",
	&"territory": "Marking territory",
	&"placement": "Placing sites",
	&"late_gate": "Checking the map",
	&"formations": "Finding the cliffs",
	&"rock_cut": "Cutting back to the rock",
	&"network": "Routing the network",
	&"placing": "Placing sites",
	&"detail": "Building the seabed near the start",
	&"done": "Ready",
}

## The stage now shown (a key of [constant STAGE_NAMES]) and the bar, 0..1.
var stage: StringName = &"landforms"
var progress: float = 0.0

var _label: Label = null
var _bar: ProgressBar = null


## The bar's value while the generator is in [param stage]'s run and [param job_progress] (0..1) is spent.
static func generation_fraction(job_progress: float) -> float:
	return GENERATION_SHARE * clampf(job_progress, 0.0, 1.0)


## The bar's value while [param done] of [param total] start-area detail tiles are in.
static func detail_fraction(done: int, total: int) -> float:
	var t: float = 1.0 if total <= 0 else clampf(float(done) / float(total), 0.0, 1.0)
	var base: float = GENERATION_SHARE + PLACING_SHARE
	return base + (1.0 - base) * t


func _init() -> void:
	layer = LAYER
	name = "LoadingScreen"


func _ready() -> void:
	var back: ColorRect = ColorRect.new()
	back.color = Palette.main().color(&"info_black")
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(back)
	var box: VBoxContainer = VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.custom_minimum_size = Vector2(520.0, 0.0)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	back.add_child(box)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_label)
	_bar = ProgressBar.new()
	_bar.min_value = 0.0
	_bar.max_value = 1.0
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(520.0, 14.0)
	box.add_child(_bar)
	_refresh()


## Shows [param new_stage] and moves the bar to [param fraction] (0..1); the bar only ever goes forward.
func update(new_stage: StringName, fraction: float) -> void:
	stage = new_stage
	progress = maxf(progress, clampf(fraction, 0.0, 1.0))
	_refresh()


## The text now on the stage line.
func stage_text() -> String:
	return STAGE_NAMES.get(stage, String(stage)) as String


## Frees the screen when [param site] reports its start area ready.
func attach(site: TerrainSite) -> void:
	if site.start_ready.is_connected(finish):
		return
	site.start_ready.connect(finish, CONNECT_ONE_SHOT)


func finish() -> void:
	stage = &"done"
	progress = 1.0
	if is_inside_tree():
		queue_free()
	else:
		free()


func _refresh() -> void:
	if _label != null:
		_label.text = stage_text()
		_bar.value = progress
