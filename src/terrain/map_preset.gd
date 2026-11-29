class_name MapPreset
extends Resource
## What a dive map promises before generation: its size, its two grids and the depth range its ground spans.
## Defaults reproduce tools/terrain_sketch (the golden-ratio 1.7 x 2.75 km site).

@export var width_m: float = 1700.0
@export var length_m: float = 2750.0
## Macro grid spacing (m): landforms, erosion, placement.
@export var cell_m: float = 10.0
## Detail grid spacing (m): tiles built in the background.
@export var detail_cell_m: float = 2.0
## Detail tile edge in detail cells (64 cells is 128 m at 2 m).
@export var tile_cells: int = 64
## Detail tile margin in cells, so slump matches across seams.
@export var tile_margin_cells: int = 4
## The highest ground (world y, m).
@export var depth_shallow: float = -60.0
## The lowest ground (world y, m).
@export var depth_deep: float = -650.0


## Macro cells along x.
func nx() -> int:
	return int(round(width_m / cell_m)) + 1


## Macro cells along z.
func nz() -> int:
	return int(round(length_m / cell_m)) + 1


## Detail cells along x.
func detail_nx() -> int:
	return int(round(width_m / detail_cell_m)) + 1


## Detail cells along z.
func detail_nz() -> int:
	return int(round(length_m / detail_cell_m)) + 1


## Fine cells per macro cell (5 for 10 m and 2 m).
func detail_factor() -> int:
	return int(round(cell_m / detail_cell_m))


## Depth span of the ground, shallow minus deep (m).
func span_m() -> float:
	return depth_shallow - depth_deep
